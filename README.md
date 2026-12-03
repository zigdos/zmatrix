# ZMatrix

Digital rain for the terminal, in the spirit of cmatrix, written in Zig.
Originally a ZDOS program, it now runs on Linux, macOS, Windows, and the BSDs.

`zmatrix [-u]`

Any key ends it. `-u` adds katakana, math, and block characters, if the
terminal font has them. When the window changes size, ZMatrix starts
again at the new size.

## Download

Get the latest release from [releases](../../releases) of this repo.

## Building

Needs Zig 0.14.

For this machine, into zig-out/bin/zmatrix:  
`zig build -Doptimize=ReleaseSmall`

For another system, here Windows on x86-64:  
`zig build -Dtarget=x86_64-windows -Doptimize=ReleaseSmall`

Release packages for Linux, macOS, and Windows (x86-64, ARM64; Linux also
RISC-V), into zig-out/dist with SHA256SUMS:  
`zig build dist`

`zig build dist` calls `tar`, `zip`, and `sha256sum` (`shasum` on macOS);
the package names take the version from `build.zig.zon`.

Linux binaries are static and work on any distribution. Windows needs version
10 or later for escape sequences in the console. On FreeBSD, NetBSD, and
OpenBSD, build on the machine itself: ZMatrix links the C library there, and
Zig 0.14 can't cross-compile it.
