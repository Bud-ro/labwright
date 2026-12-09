#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
mode=${LW_MODE:-release}
objects="$here/obj/$mode"
library="$here/lib"
mkdir -p "$objects"
code_pages="$objects/code_pages.o"
(cd "$here" && ld -r -z noexecstack -b binary -o "$code_pages.tmp" data/code_pages.bin)
objcopy --rename-section .data=.rodata,alloc,load,readonly,data,contents --set-section-alignment .data=2 \
  --redefine-sym _binary_data_code_pages_bin_start=lw_spark_code_page_table \
  --strip-symbol _binary_data_code_pages_bin_end --strip-symbol _binary_data_code_pages_bin_size \
  "$code_pages.tmp" "$code_pages"
rm -f "$code_pages.tmp"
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
