#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
zig=${ZIG:-zig}
cc=${CC:-cc}
optimize=ReleaseFast
sanitize=""
if [ "${LW_MODE:-release}" = checked ]; then
  optimize=ReleaseSafe
  sanitize="-fsanitize=address,undefined -fno-sanitize-recover=all"
fi
(cd "$here/../zig" && "$zig" build -Doptimize=$optimize)
out="$here/../zig/zig-out"
"$cc" -std=c11 -O2 -Wall -Wextra -Werror $sanitize -I"$out/include" "$here/conformance.c" "$out/lib/liblabwright_rsrc.a" -o "$out/conformance"
exec "$out/conformance" "$@"
