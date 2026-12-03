// The terminal for zmatrix: termios and ANSI escape sequences on Linux,
// macOS, and the BSDs, the console API on Windows 10 and later. While zmatrix
// runs (start() .. restore()) it is in raw mode on the alternate screen.
const std = @import("std");
const builtin = @import("builtin");

const is_windows = builtin.os.tag == .windows;
const posix = std.posix;
const windows = std.os.windows;

pub const allocator = std.heap.smp_allocator;

// ---- Output ----

// The 16 colors of a VGA text screen, in its order
pub const Color = enum(u8) {
    black,
    blue,
    green,
    cyan,
    red,
    magenta,
    brown,
    light_gray,
    dark_gray,
    light_blue,
    light_green,
    light_cyan,
    light_red,
    light_magenta,
    yellow,
    white,
};

// Screen output is collected here and written by flushOut(): one write per
// frame instead of one per color change (slow on the Windows console)
var out_buf: [32 * 1024]u8 = undefined;
var out_len: usize = 0;

pub fn print(str: []const u8) void {
    var s = str;
    while (s.len > 0) {
        if (out_len == out_buf.len) flushOut();
        const n = @min(s.len, out_buf.len - out_len);
        @memcpy(out_buf[out_len..][0..n], s[0..n]);
        out_len += n;
        s = s[n..];
    }
}

pub fn flushOut() void {
    std.io.getStdOut().writeAll(out_buf[0..out_len]) catch {};
    out_len = 0;
}

// Unbuffered, for the lines before and after the full screen
pub fn printf(comptime fmt: []const u8, args: anytype) void {
    std.io.getStdOut().writer().print(fmt, args) catch {};
}

pub fn eprintf(comptime fmt: []const u8, args: anytype) void {
    std.io.getStdErr().writer().print(fmt, args) catch {};
}

// VGA's color numbers as ANSI's (red and blue swap places)
const ansi = [8]u8{ 0, 4, 2, 6, 1, 5, 3, 7 };

pub fn setColor(fg: Color, bg: Color) void {
    const f = @intFromEnum(fg);
    const b = @intFromEnum(bg);
    var buf: [16]u8 = undefined;
    // Light gray on black as the terminal default colors (39, 49):
    const fg_code: u8 = if (f == 7 and b == 0) 39 else @as(u8, if (f >= 8) 90 else 30) + ansi[f & 7];
    const bg_code: u8 = if (b == 0) 49 else @as(u8, if (b >= 8) 100 else 40) + ansi[b & 7];
    print(std.fmt.bufPrint(&buf, "\x1b[{d};{d}m", .{ fg_code, bg_code }) catch return);
}

pub fn setCursor(col: u32, row: u32) void {
    var buf: [24]u8 = undefined;
    print(std.fmt.bufPrint(&buf, "\x1b[{d};{d}H", .{ row + 1, col + 1 }) catch return);
}

pub fn clearScreen() void {
    print("\x1b[2J\x1b[H");
}

pub fn showCursor(visible: bool) void {
    print(if (visible) "\x1b[?25h" else "\x1b[?25l");
}

pub fn isTerminal() bool {
    return std.io.getStdOut().isTty() and std.io.getStdIn().isTty();
}

pub const Pos = struct { col: u32, row: u32 };

pub fn screenSize() Pos {
    const fallback: Pos = .{ .col = 80, .row = 24 };
    if (is_windows) {
        var info: windows.CONSOLE_SCREEN_BUFFER_INFO = undefined;
        if (windows.kernel32.GetConsoleScreenBufferInfo(std.io.getStdOut().handle, &info) == 0) return fallback;
        const w = info.srWindow;
        return .{ .col = @intCast(w.Right - w.Left + 1), .row = @intCast(w.Bottom - w.Top + 1) };
    }
    var ws: posix.winsize = undefined;
    const fd = posix.STDOUT_FILENO;
    const ok = if (builtin.os.tag == .linux)
        std.os.linux.ioctl(fd, std.os.linux.T.IOCGWINSZ, @intFromPtr(&ws)) == 0
    else
        std.c.ioctl(fd, @bitCast(@as(c_uint, std.c.T.IOCGWINSZ)), &ws) == 0;
    if (!ok or ws.col == 0 or ws.row == 0) return fallback;
    return .{ .col = ws.col, .row = ws.row };
}

// ---- Raw mode ----

var active = false;
var saved_termios: if (is_windows) void else posix.termios = undefined;
var saved_in_mode: windows.DWORD = 0;
var saved_out_mode: windows.DWORD = 0;
var saved_out_cp: windows.UINT = 0;

// Raw mode: Ctrl-C is a key like the others
pub fn start() void {
    if (active) return;
    if (is_windows) {
        const in = std.io.getStdIn().handle;
        const out = std.io.getStdOut().handle;
        _ = windows.kernel32.GetConsoleMode(in, &saved_in_mode);
        _ = windows.kernel32.GetConsoleMode(out, &saved_out_mode);
        saved_out_cp = windows.kernel32.GetConsoleOutputCP();
        const window_input = 0x0008;
        const extended_flags = 0x0080; // with quick edit off: the mouse doesn't select
        _ = windows.kernel32.SetConsoleMode(in, window_input | extended_flags);
        const processed_output = 0x0001;
        _ = windows.kernel32.SetConsoleMode(out, processed_output | windows.ENABLE_VIRTUAL_TERMINAL_PROCESSING);
        _ = windows.kernel32.SetConsoleOutputCP(65001); // UTF-8
    } else {
        saved_termios = posix.tcgetattr(posix.STDIN_FILENO) catch return;
        var t = saved_termios;
        t.iflag.BRKINT = false;
        t.iflag.ICRNL = false;
        t.iflag.INPCK = false;
        t.iflag.ISTRIP = false;
        t.iflag.IXON = false;
        t.oflag.OPOST = false;
        t.cflag.CSIZE = .CS8;
        t.lflag.ECHO = false;
        t.lflag.ICANON = false;
        t.lflag.IEXTEN = false;
        t.lflag.ISIG = false;
        t.cc[@intFromEnum(posix.V.MIN)] = 1;
        t.cc[@intFromEnum(posix.V.TIME)] = 0;
        posix.tcsetattr(posix.STDIN_FILENO, .FLUSH, t) catch return;
    }
    active = true;
    print("\x1b[?1049h"); // the alternate screen
    flushOut();
}

// Back to the terminal as it was; also for a panic, safe to repeat
pub fn restore() void {
    if (!active) return;
    active = false;
    print("\x1b[0m\x1b[2J\x1b[?25h\x1b[?1049l");
    flushOut();
    if (is_windows) {
        _ = windows.kernel32.SetConsoleMode(std.io.getStdIn().handle, saved_in_mode);
        _ = windows.kernel32.SetConsoleMode(std.io.getStdOut().handle, saved_out_mode);
        if (saved_out_cp != 0) _ = windows.kernel32.SetConsoleOutputCP(saved_out_cp);
    } else {
        posix.tcsetattr(posix.STDIN_FILENO, .FLUSH, saved_termios) catch {};
    }
}

// ---- Keys ----

// Whether a key was pressed (read and forgotten); never waits
pub fn keyPressed() bool {
    if (is_windows) {
        const in = std.io.getStdIn().handle;
        while (true) {
            var count: windows.DWORD = 0;
            if (GetNumberOfConsoleInputEvents(in, &count) == 0 or count == 0) return false;
            var rec: INPUT_RECORD = undefined;
            var got: windows.DWORD = 0;
            if (ReadConsoleInputW(in, @ptrCast(&rec), 1, &got) == 0 or got == 0) return false;
            if (rec.EventType == key_event and rec.Event.bKeyDown != 0) return true;
        }
    }
    var fds = [_]posix.pollfd{.{ .fd = posix.STDIN_FILENO, .events = posix.POLL.IN, .revents = 0 }};
    const ready = posix.poll(&fds, 0) catch return false;
    if (ready == 0) return false;
    var buf: [64]u8 = undefined;
    _ = posix.read(posix.STDIN_FILENO, &buf) catch {};
    return true;
}

// Windows console input records
const KEY_EVENT_RECORD = extern struct {
    bKeyDown: windows.BOOL,
    wRepeatCount: windows.WORD,
    wVirtualKeyCode: windows.WORD,
    wVirtualScanCode: windows.WORD,
    UnicodeChar: windows.WCHAR,
    dwControlKeyState: windows.DWORD,
};
const INPUT_RECORD = extern struct {
    EventType: windows.WORD,
    Event: KEY_EVENT_RECORD, // the largest of the event kinds (16 bytes)
};
const key_event = 0x0001;

extern "kernel32" fn ReadConsoleInputW(in: windows.HANDLE, buf: [*]INPUT_RECORD, len: windows.DWORD, read: *windows.DWORD) callconv(.winapi) windows.BOOL;
extern "kernel32" fn GetNumberOfConsoleInputEvents(in: windows.HANDLE, count: *windows.DWORD) callconv(.winapi) windows.BOOL;
