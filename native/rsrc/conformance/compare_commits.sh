#!/bin/sh
set -eu
usage="usage: compare_commits.sh BASE_REV CORPUS_DIR"
base=${1:?$usage}
corpus=${2:?$usage}
here=$(cd "$(dirname "$0")" && pwd)
root=$(git -C "$here" rev-parse --show-toplevel)
zig=${ZIG:-zig}
cc=${CC:-cc}
jobs=${JOBS:-$(nproc)}
shown=${SHOWN:-5}
work=$(mktemp -d "${TMPDIR:-/tmp}/lw_compare_commits.XXXXXX")
trap 'rm -rf "$work"' EXIT

build() {
  (cd "$1/native/rsrc/zig" && "$zig" build -Doptimize=ReleaseFast --prefix "$work/$2")
  describe=""
  [ -f "$work/$2/lib/liblabwright_rsrc_describe.a" ] && describe="$work/$2/lib/liblabwright_rsrc_describe.a"
  "$cc" -std=c2x -O2 -I"$work/$2/include" -I"$1/native/rsrc/conformance" "$1/native/rsrc/conformance/conformance.c" "$work/$2/lib/liblabwright_rsrc.a" $describe -o "$work/$2/conformance"
}

mkdir "$work/src"
git -C "$root" archive "$base" native/rsrc | tar -x -C "$work/src"
build "$work/src" base
build "$root" head

find -H "$corpus" -name .git -prune -o -type f -print | LC_ALL=C sort | tr '\n' '\0' |
  xargs -0 -n 1 -P "$jobs" sh -c '
    work=$1 file=$2 o=$1/$$
    "$work/base/conformance" --dump "$file" >"$o.a" 2>&1 || true
    "$work/head/conformance" --dump "$file" >"$o.b" 2>&1 || true
    if ! cmp -s "$o.a" "$o.b"; then
      for side in a b; do awk "/^document /{t=\"document\"} /^status /{t=\"status\"} /^table /{t=\$2} {print t \"\t\" \$0}" "$o.$side" >"$o.$side.t"; done
      printf "%s\t%s\n" "$file" "$(diff "$o.a.t" "$o.b.t" | sed -n "s/^[<>] \([^\t]*\)\t.*/\1/p" | sort -u | tr "\n" " ")"
    fi
    rm -f "$o.a" "$o.b" "$o.a.t" "$o.b.t"
  ' sh "$work" >"$work/differing"

files=$(find -H "$corpus" -name .git -prune -o -type f -print | wc -l)
echo "files $files  differing $(wc -l <"$work/differing")  ($base against the working tree)"
awk -F '\t' '{ n = split($2, t, " "); for (i = 1; i <= n; i++) count[t[i]]++ } END { for (k in count) printf "table %s differs in %d files\n", k, count[k] }' "$work/differing" | sort
LC_ALL=C sort "$work/differing" | head -n "$shown" | awk -F '\t' '{ sub(/ $/, "", $2); print "differs: " $1 " (" $2 ")" }'
! [ -s "$work/differing" ]
