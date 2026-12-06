#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
mode=${LW_MODE:-release}
objects="$here/obj/$mode"
library="$here/lib"
gprbuild -q -p -P "$here/labwright_rsrc.gpr" -XLW_MODE="$mode"
mkdir -p "$library"
combined="$objects/labwright_rsrc_combined.o"
rm -f "$combined"
ld -r -o "$combined.tmp" "$objects"/*.o
objcopy --keep-global-symbols="$here/exports.txt" "$combined.tmp" "$combined"
rm -f "$combined.tmp"
rm -f "$library/liblabwright_rsrc_$mode.a"
ar rcs "$library/liblabwright_rsrc_$mode.a" "$combined"
if [ "$mode" = release ]; then
  cp "$library/liblabwright_rsrc_release.a" "$library/liblabwright_rsrc.a"
  cc -shared -o "$library/liblabwright_rsrc.so" "$combined" -ldeflate
fi
