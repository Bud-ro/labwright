#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
rsrc=$(cd "$here/.." && pwd)
corpus=${1:?usage: compare_dumps.sh CORPUS_DIR}
zig_root=${ZIG_ROOT:-$rsrc}
zig=${ZIG:-zig}
jobs=${JOBS:-$(nproc)}
work=${TMPDIR:-/tmp}/lw_compare_dumps.$$
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

(cd "$zig_root/zig" && "$zig" build -Doptimize=ReleaseFast)
cc -std=c11 -O2 -I"$zig_root/include" "$zig_root/conformance/conformance.c" "$zig_root/zig/zig-out/lib/liblabwright_rsrc.a" -ldeflate -o "$work/zig_suite"
"$here/build.sh"
cc -std=c11 -O2 -I"$rsrc/include" "$rsrc/conformance/conformance.c" "$here/lib/liblabwright_rsrc.a" -ldeflate -o "$work/spark_suite"

cat >"$work/one.sh" <<'EOF'
#!/bin/sh
work=$1
file=$2
strip='/^table /{skip = ($2 == "lw_rule_info")} /^document /{skip = 0} !skip'
spark=$("$work/spark_suite" --dump "$file" | awk "$strip" | tee "$work/fa.$$" | md5sum)
fa=$(awk '/^table /{item = ($2 == "lw_item")} item && / kind=3$/ {found = 1} END {print found ? 1 : 0}' "$work/fa.$$")
rm -f "$work/fa.$$"
zig=$("$work/zig_suite" --dump "$file" | awk "$strip" | md5sum)
same=$([ "$spark" = "$zig" ] && echo 1 || echo 0)
printf '%s %s %s\n' "$same" "$fa" "$file"
EOF
chmod +x "$work/one.sh"

find "$corpus" -name .git -prune -o -type f -print | LC_ALL=C sort | tr '\n' '\0' |
  xargs -0 -n 1 -P "$jobs" "$work/one.sh" "$work" >"$work/results"

awk '
  { files++; if ($2) fa++; if (!$1) { differ++; if ($2) differ_fa++; else differ_plain++ } }
  END {
    printf "files %d  differing %d\n", files, differ
    printf "files with a 0xfa item %d  of them differing %d\n", fa, differ_fa
    printf "files without a 0xfa item %d  of them differing %d\n", files - fa, differ_plain
  }' "$work/results"
awk '!$1 && !$2 { print "differs without a 0xfa item: " substr($0, 5) }' "$work/results" | head -20
