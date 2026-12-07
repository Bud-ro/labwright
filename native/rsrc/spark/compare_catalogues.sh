#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
rsrc=$(cd "$here/.." && pwd)
zig_root=${ZIG_ROOT:-$rsrc}
zig=${ZIG:-zig}
work=${TMPDIR:-/tmp}/lw_compare_catalogues.$$
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT
(cd "$zig_root/zig" && "$zig" build -Doptimize=ReleaseFast)
cc -std=c11 -O1 -Wall -Wextra -Werror -I"$zig_root/include" "$here/tool/gen_tables.c" "$zig_root/zig/zig-out/lib/liblabwright_rsrc.a" -ldeflate -lm -o "$work/gen_tables"
"$work/gen_tables" "$work/lw-table_rows.ads" "$work/lw-catalogue_data.ads" "$work/table_layout.adb" "$zig_root/zig/src/code_pages.zig" \
  "$work/lw-code_page_data.ads" "$work/lw-code_page_data.adb" "$work/lw-coverage_fields.ads"
if [ "${1:-}" = --write ]; then
  cp "$work/lw-table_rows.ads" "$work/lw-catalogue_data.ads" "$work/lw-code_page_data.ads" "$work/lw-code_page_data.adb" \
    "$work/lw-coverage_fields.ads" "$here/src/"
  cp "$work/table_layout.adb" "$here/tests/"
  echo "compare_catalogues: generated tables written"
  exit 0
fi
status=0
for f in src/lw-table_rows.ads src/lw-catalogue_data.ads src/lw-code_page_data.ads src/lw-code_page_data.adb src/lw-coverage_fields.ads \
  tests/table_layout.adb; do
  cmp -s "$work/$(basename "$f")" "$here/$f" || {
    echo "compare_catalogues: $f differs from what the Zig library generates; run compare_catalogues.sh --write"
    diff "$here/$f" "$work/$(basename "$f")" | head -20
    status=1
  }
done
[ "$status" -eq 0 ] && echo "compare_catalogues: the generated tables are the Zig library's"
exit "$status"
