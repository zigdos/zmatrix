// zmatrix [-u]: falling green characters, as cmatrix
// -u adds katakana, math, and block glyphs, if the font has them.
const std = @import("std");
const term = @import("term.zig");

const black: term.Color = .black;
const green: term.Color = .green;
const light_green: term.Color = .light_green;
const white: term.Color = .white;

// Cells behind the white head that stay light green:
const light_len: i32 = 3;

const ascii_set = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz" ++
    "@#$%&*+=<>?/\\|~^!:;{}[]()";

const utf8_set = [_][]const u8{
    "ｱ", "ｲ", "ｳ", "ｴ", "ｵ", "ｶ", "ｷ", "ｸ", "ｹ", "ｺ", "ｻ", "ｼ", "ｽ", "ｾ", "ｿ", "ﾀ", "ﾁ", "ﾂ", "ﾃ", "ﾄ",
    "ﾅ", "ﾆ", "ﾇ", "ﾈ", "ﾉ", "ﾊ", "ﾋ", "ﾌ", "ﾍ", "ﾎ", "ﾏ", "ﾐ", "ﾑ", "ﾒ", "ﾓ", "ﾔ", "ﾕ", "ﾖ", "ﾗ", "ﾘ",
    "ﾙ", "ﾚ", "ﾛ", "ﾜ", "ﾝ", "∑", "∂", "∆", "∇", "∞", "≈", "≠", "±",  "√", "∫", "Ω",  "Ж",  "Ψ",  "Φ",  "λ",
    "π",  "§",  "¶",  "░", "▒", "▓", "╬", "╫", "◊", "¤",
};

const empty: u8 = 255;

const Drop = struct {
    head: i32,
    len: i32,
    delay: u8,
    tick: u8,
};

const Matrix = struct {
    cols: u32,
    rows: u32,
    utf8: bool,
    rng: std.Random,
    grid: []u8, // glyph index per cell, `empty` if blank
    drops: []Drop,

    fn glyphCount(self: *const Matrix) u32 {
        return if (self.utf8) ascii_set.len + utf8_set.len else ascii_set.len;
    }

    fn glyph(self: *const Matrix, i: u8) []const u8 {
        _ = self;
        if (i < ascii_set.len) return ascii_set[i..][0..1];
        return utf8_set[i - ascii_set.len];
    }

    fn randomGlyph(self: *Matrix) u8 {
        return @intCast(self.rng.uintLessThan(u32, self.glyphCount()));
    }

    fn put(self: *Matrix, col: u32, row: u32, g: []const u8, fg: term.Color) void {
        // The bottom-right cell would scroll the screen:
        if (row == self.rows - 1 and col == self.cols - 1) return;
        term.setCursor(col, row);
        term.setColor(fg, black);
        term.print(g);
    }

    fn cell(self: *Matrix, col: u32, row: i32) ?*u8 {
        if (row < 0 or row >= @as(i32, @intCast(self.rows))) return null;
        return &self.grid[@as(usize, @intCast(row)) * self.cols + col];
    }

    fn resetDrop(self: *Matrix, d: *Drop, first: bool) void {
        const rows: i32 = @intCast(self.rows);
        d.len = 4 + @as(i32, @intCast(self.rng.uintLessThan(u32, @max(self.rows, 6) - 2)));
        d.delay = 1 + @as(u8, @intCast(self.rng.uintLessThan(u32, 3)));
        d.tick = 0;
        const spread: u32 = if (first) self.rows * 2 else self.rows / 2 + 1;
        d.head = -@as(i32, @intCast(self.rng.uintLessThan(u32, spread)));
        _ = rows;
    }

    fn step(self: *Matrix) void {
        var col: u32 = 0;
        while (col < self.cols) : (col += 1) {
            const d = &self.drops[col];
            d.tick += 1;
            if (d.tick < d.delay) continue;
            d.tick = 0;
            d.head += 1;

            // New head glyph, white:
            if (self.cell(col, d.head)) |c| {
                c.* = self.randomGlyph();
                self.put(col, @intCast(d.head), self.glyph(c.*), white);
            }
            // The cell behind the head becomes light green:
            if (self.cell(col, d.head - 1)) |c| {
                if (c.* != empty) self.put(col, @intCast(d.head - 1), self.glyph(c.*), light_green);
            }
            // After light_len cells, light green cools down to green:
            if (self.cell(col, d.head - 1 - light_len)) |c| {
                if (c.* != empty) self.put(col, @intCast(d.head - 1 - light_len), self.glyph(c.*), green);
            }
            // Occasional glitch: a glyph in the trail changes:
            if (self.rng.uintLessThan(u32, 8) == 0) {
                const off: i32 = light_len + 2 + @as(i32, @intCast(self.rng.uintLessThan(u32, @intCast(d.len))));
                if (self.cell(col, d.head - off)) |c| {
                    if (c.* != empty) {
                        c.* = self.randomGlyph();
                        self.put(col, @intCast(d.head - off), self.glyph(c.*), green);
                    }
                }
            }
            // The end of the trail disappears:
            if (self.cell(col, d.head - d.len)) |c| {
                c.* = empty;
                self.put(col, @intCast(d.head - d.len), " ", green);
            }
            // Fully off the screen: a new drop:
            if (d.head - d.len >= @as(i32, @intCast(self.rows))) self.resetDrop(d, false);
        }
    }
};

fn hasFlag(args: []const []const u8, flag: []const u8) bool {
    for (args) |a| {
        if (std.ascii.eqlIgnoreCase(a, flag)) return true;
    }
    return false;
}

// The matrix for the window's size; a new one when the size changes
fn run(utf8: bool) bool {
    const size = term.screenSize();
    const cols = size.col;
    const rows = size.row;
    if (cols < 2 or rows < 2) return false;

    const grid = term.allocator.alloc(u8, @as(usize, cols) * rows) catch return false;
    defer term.allocator.free(grid);
    @memset(grid, empty);
    const drops = term.allocator.alloc(Drop, cols) catch return false;
    defer term.allocator.free(drops);

    var prng = std.Random.DefaultPrng.init(@as(u64, @bitCast(std.time.milliTimestamp())) ^ 0x5DEECE66D);
    var m: Matrix = .{
        .cols = cols,
        .rows = rows,
        .utf8 = utf8,
        .rng = prng.random(),
        .grid = grid,
        .drops = drops,
    };
    for (m.drops) |*d| m.resetDrop(d, true);

    term.setColor(green, black);
    term.clearScreen();
    term.flushOut();
    while (true) {
        if (term.keyPressed()) return false;
        const now = term.screenSize();
        if (now.col != cols or now.row != rows) return true;
        m.step();
        term.flushOut();
        std.time.sleep(56 * std.time.ns_per_ms);
    }
}

pub fn main(args: []const []const u8) u8 {
    if (hasFlag(args, "-h") or hasFlag(args, "--help") or hasFlag(args, "/?")) {
        term.printf("Usage: zmatrix [-u]\n  -u  also use katakana and other UTF-8 glyphs\nPress any key to quit.\n", .{});
        return 0;
    }
    if (!term.isTerminal()) {
        term.eprintf("zmatrix needs a terminal\n", .{});
        return 1;
    }
    term.start();
    term.showCursor(false);
    while (run(hasFlag(args, "-u"))) {}
    term.restore();
    return 0;
}
