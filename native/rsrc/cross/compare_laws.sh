#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
rsrc=$(cd "$here/.." && pwd)
spark="$rsrc/spark"
corpus=$(cd "${1:?usage: compare_laws.sh CORPUS_DIR}" && pwd)
zig=${ZIG:-zig}
work=${TMPDIR:-/tmp}/lw_compare_laws.$$
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

(cd "$rsrc/zig" && "$zig" build laws-exe)
"$spark/build.sh"
gprbuild -q -p -P "$spark/laws/laws.gpr" -XLW_MODE=release
zig_laws="$rsrc/zig/zig-out/bin/laws"
spark_laws="$spark/obj/laws/laws"

"$zig_laws" --list | grep -v ' stated: ' >"$work/zig_list"
"$spark_laws" --list | grep -v ' stated: ' >"$work/spark_list"
grep -v ' not implemented here: ' "$work/spark_list" >"$work/spark_shared" || true
cut -d' ' -f1 "$work/zig_list" | sort >"$work/zig_names"
cut -d' ' -f1 "$work/spark_list" | sort >"$work/spark_names"
cut -d' ' -f1 "$work/spark_shared" | sort >"$work/shared_names"

failed=0
if ! diff -u "$work/zig_names" "$work/spark_names"; then
  echo "compare_laws: the two programs do not name the same laws"
  failed=1
fi
grep -F -x -f "$work/spark_shared" "$work/zig_list" | sort >"$work/zig_shared" || true
if ! diff -u "$work/zig_shared" "$(sort "$work/spark_shared" >"$work/spark_sorted" && echo "$work/spark_sorted")"; then
  echo "compare_laws: a shared law has a different statement"
  failed=1
fi

results() {
  sed -n 's/^[a-zA-Z/]* *\([a-z0-9_]*\) documents \([0-9]*\) violating \([0-9]*\) violations \([0-9]*\).*/\1 \2 \3 \4/p' "$1" | grep -F -w -f "$work/shared_names" | sort
}
"$zig_laws" "$corpus" >"$work/zig_run" || true
"$spark_laws" "$corpus" >"$work/spark_run" || true
results "$work/zig_run" >"$work/zig_results"
results "$work/spark_run" >"$work/spark_results"
if ! diff -u "$work/zig_results" "$work/spark_results"; then
  echo "compare_laws: a shared law checks other documents or finds other violations"
  failed=1
fi
echo "compare_laws: $(wc -l <"$work/shared_names") shared laws, $(($(wc -l <"$work/zig_names") - $(wc -l <"$work/shared_names"))) only in Zig"
exit "$failed"
