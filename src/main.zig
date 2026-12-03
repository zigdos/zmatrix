// zmatrix for Linux, macOS, the BSDs, and Windows: the command line.
//     zmatrix [-u]
const std = @import("std");
const zmatrix = @import("zmatrix.zig");
const term = @import("term.zig");

pub fn main() u8 {
    const args = std.process.argsAlloc(term.allocator) catch return 1;
    defer std.process.argsFree(term.allocator, args);
    return zmatrix.main(args[1..]);
}

// A crash leaves the terminal usable: out of raw mode and the alternate screen
pub const panic = std.debug.FullPanic(panicRestore);

fn panicRestore(msg: []const u8, first_trace_addr: ?usize) noreturn {
    term.restore();
    std.debug.defaultPanic(msg, first_trace_addr);
}
