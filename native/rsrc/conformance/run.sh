#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
zig=${ZIG:-zig}
cc=${CC:-cc}
(cd "$here/../zig" && "$zig" build -Doptimize=ReleaseFast -Dverify-decode="${VERIFY_DECODE:-true}")
out="$here/../zig/zig-out"
"$cc" -std=c11 -O2 -Wall -Wextra -Werror -I"$out/include" "$here/conformance.c" "$out/lib/liblabwright_rsrc.a" -o "$out/conformance"
exec "$out/conformance" "$@"
