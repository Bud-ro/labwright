#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
rsrc=$(cd "$here/.." && pwd)
spark="$rsrc/spark"
corpus=${1:?usage: compare_dumps.sh CORPUS_DIR}
zig_root=${ZIG_ROOT:-$rsrc}
zig=${ZIG:-zig}
jobs=${JOBS:-$(nproc)}
work=${TMPDIR:-/tmp}/lw_compare_dumps.$$
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

whole=${WHOLE:-"file heap record item type_map type_map_entry heap_types data_space data_slot link_list link link_part text_block number_block number_record digest version save_record history font_table font type_ref icon image picture picture_chunk code code_region code_import code_fixup tag_store tag_entry variant icon_edit icon_layer print metafile metafile_record text_record c_heap directory directory_entry tag class attribute type_code link_kind refnum_kind measure_flavour primitive primitive_terminal rule enum object reference object_text label text_run type_view type_member link_name link_path summary structure frame case_range constant derived_word derived_text node terminal wire wire_end wire_segment control pane_slot draw utf8_text coverage"}
prefix=${PREFIX:-"word text type_pool type"}
by_table="section deviation extent fault"
rules=${RULES:-"0 1 2 3 4 5 6 7 8 9 10 11"}
reasons=${REASONS:-"0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21"}

(cd "$zig_root/zig" && "$zig" build -Doptimize=ReleaseFast)
cc -std=c11 -O2 -I"$zig_root/include" "$zig_root/conformance/conformance.c" "$zig_root/zig/zig-out/lib/liblabwright_rsrc.a" -ldeflate -o "$work/zig_suite"
"$spark/build.sh"
cc -std=c11 -O2 -I"$rsrc/include" "${LW_CONFORMANCE:-$rsrc/conformance/conformance.c}" "$spark/lib/liblabwright_rsrc.a" -ldeflate -o "$work/spark_suite"

cat >"$work/filter.awk" <<'EOF'
BEGIN {
  split("file section opaque deviation word text heap record item type_pool type type_map type_map_entry heap_types data_space data_slot link_list link link_part text_block number_block number_record digest version save_record history font_table font type_ref icon image picture picture_chunk code code_region code_import code_fixup tag_store tag_entry variant icon_edit icon_layer print metafile metafile_record text_record c_heap directory directory_entry fault object reference extent node terminal wire wire_end wire_segment structure frame case_range constant control draw derived_word derived_text link_name link_path type_view type_member pane_slot summary utf8_text coverage object_text label text_run tag class attribute type_code link_kind refnum_kind measure_flavour primitive primitive_terminal rule enum", names, " ")
  for (i in names) id[names[i]] = i - 1
  n = split(whole, w, " "); for (i = 1; i <= n; i++) { keep[id[w[i]]] = "whole"; filled[id[w[i]]] = 1 }
  n = split(prefix, w, " "); for (i = 1; i <= n; i++) { keep[id[w[i]]] = "prefix"; filled[id[w[i]]] = 1 }
  n = split(by_table, w, " "); for (i = 1; i <= n; i++) keep[id[w[i]]] = "rows"
  filled[id["section"]] = 1
  n = split(reasons, w, " "); for (i = 1; i <= n; i++) reason_kept[w[i]] = 1
  n = split(rules, w, " "); for (i = 1; i <= n; i++) rule_kept[w[i]] = 1
  filled[id["deviation"]] = 1
  if (limits != "") while ((getline line < limits) > 0) { split(line, f, " "); limit[f[1] " " f[2]] = f[3] }
}
/^document / { doc = $2; t = -1; print; next }
/^table / { t++; mode = keep[t]; row = 0; if (mode != "") print "table " t; next }
{
  if (mode == "") next
  if (mode == "prefix") {
    key = doc " " t
    if (key in limit && row >= limit[key]) next
    row++
    print
    next
  }
  if (mode == "rows" && t == id["section"]) {
    match($0, / body_table=[0-9]+/)
    table = substr($0, RSTART + 12, RLENGTH - 12) + 0
    if (!(table in filled) && table != id["file"]) sub(/ body_table=[0-9]+ body=[0-9a-z]+/, " body_table=* body=*")
    print
    next
  }
  if (mode == "rows" && t == id["deviation"]) {
    match($0, / rule=[0-9]+/)
    rule = substr($0, RSTART + 6, RLENGTH - 6) + 0
    dev_rule[doc " " row] = rule
    row++
    if (!(rule in rule_kept)) next
    kept_devs[doc]++
    if (doc " dev" in limit && kept_devs[doc] > limit[doc " dev"]) next
    print
    next
  }
  if (mode == "rows" && t == id["extent"]) {
    gsub(/ reserved=[0-9]+/, "")
    match($0, / table=[0-9]+/)
    table = substr($0, RSTART + 7, RLENGTH - 7) + 0
    match($0, / row=[0-9]+/)
    which = substr($0, RSTART + 5, RLENGTH - 5) + 0
    if (table == id["deviation"] && !(dev_rule[doc " " which] in rule_kept)) next
    if ((keep[table] == "prefix" || table == id["deviation"]) && (doc " " table) in limit && which >= limit[doc " " table]) next
    sub(/^ +[0-9]+:/, "")
    if (table in filled) print
    next
  }
  if (mode == "rows" && t == id["fault"]) {
    match($0, / reason=[0-9]+/)
    reason = substr($0, RSTART + 8, RLENGTH - 8) + 0
    sub(/^ +[0-9]+:/, "")
    if (reason in reason_kept) print
    next
  }
  print
}
EOF

cat >"$work/counts.awk" <<'EOF'
BEGIN { n = split(rules, w, " "); for (i = 1; i <= n; i++) kept[w[i]] = 1 }
/^document / { doc = $2; t = -1; next }
/^table / { t++; print doc, t, $4; if (t == 3) devs[doc] = 0; next }
t == 3 { match($0, / rule=[0-9]+/); if ((substr($0, RSTART + 6, RLENGTH - 6) + 0) in kept) devs[doc]++ }
END { for (d in devs) print d, "dev", devs[d] }
EOF

cat >"$work/one.sh" <<'EOF'
#!/bin/sh
work=$1
file=$2
. "$work/lists"
"$work/spark_suite" --dump "$file" >"$work/s.$$"
awk -v rules="$rules" -f "$work/counts.awk" "$work/s.$$" >"$work/c.$$"
awk -v whole="$whole" -v prefix="$prefix" -v by_table="$by_table" -v reasons="$reasons" -v rules="$rules" -f "$work/filter.awk" "$work/s.$$" >"$work/sf.$$"
"$work/zig_suite" --dump "$file" | awk -v whole="$whole" -v prefix="$prefix" -v by_table="$by_table" -v reasons="$reasons" -v rules="$rules" -v limits="$work/c.$$" -f "$work/filter.awk" >"$work/zf.$$"
same=$(cmp -s "$work/sf.$$" "$work/zf.$$" && echo 1 || echo 0)
tables=""
[ "$same" = 1 ] || tables=$(awk '/^table /{t=$2} {print t "\t" $0}' "$work/sf.$$" | diff - "$(awk '/^table /{t=$2} {print t "\t" $0}' "$work/zf.$$" >"$work/zt.$$" && echo "$work/zt.$$")" | sed -n 's/^[<>] \([0-9]*\)\t.*/\1/p' | sort -n -u | tr '\n' ',')
rm -f "$work/s.$$" "$work/c.$$" "$work/sf.$$" "$work/zf.$$" "$work/zt.$$"
printf '%s %s %s\n' "$same" "${tables:-,}" "$file"
EOF
chmod +x "$work/one.sh"
printf 'whole="%s"\nprefix="%s"\nby_table="%s"\nreasons="%s"\nrules="%s"\n' "$whole" "$prefix" "$by_table" "$reasons" "$rules" >"$work/lists"

if [ -n "${ONE:-}" ]; then
  "$work/spark_suite" --dump "$ONE" >"$work/s"
  awk -v rules="$rules" -f "$work/counts.awk" "$work/s" >"$work/c"
  awk -v whole="$whole" -v prefix="$prefix" -v by_table="$by_table" -v reasons="$reasons" -v rules="$rules" -f "$work/filter.awk" "$work/s" >"$work/s.f"
  "$work/zig_suite" --dump "$ONE" | awk -v whole="$whole" -v prefix="$prefix" -v by_table="$by_table" -v reasons="$reasons" -v rules="$rules" -v limits="$work/c" -f "$work/filter.awk" >"$work/z.f"
  diff "$work/s.f" "$work/z.f" | head -${LINES_SHOWN:-20}
  exit 0
fi
echo "tables compared whole: $whole"
echo "tables compared on the rows the SPARK library fills: $prefix"
echo "tables compared row by row: section (the body of a section left to a table outside the lists above masked), deviation (rules $rules, on the rows the SPARK library fills), extent (rows of the tables above), fault (reasons $reasons)"
find -H "$corpus" -name .git -prune -o -type f -print | LC_ALL=C sort | tr '\n' '\0' |
  xargs -0 -n 1 -P "$jobs" "$work/one.sh" "$work" >"$work/results"

awk '{ files++; if (!$1) differ++ } END { printf "files %d  differing %d\n", files, differ }' "$work/results"
awk -v names="file section opaque deviation word text heap record item type_pool type type_map type_map_entry heap_types data_space data_slot link_list link link_part text_block number_block number_record digest version save_record history font_table font type_ref icon image picture picture_chunk code code_region code_import code_fixup tag_store tag_entry variant icon_edit icon_layer print metafile metafile_record text_record c_heap directory directory_entry fault object reference extent node terminal wire wire_end wire_segment structure frame case_range constant control draw derived_word derived_text link_name link_path type_view type_member pane_slot summary utf8_text coverage object_text label text_run tag class attribute type_code link_kind refnum_kind measure_flavour primitive primitive_terminal rule enum" '
  BEGIN { split(names, name, " ") }
  !$1 { n = split($2, t, ","); for (i = 1; i <= n; i++) if (t[i] != "") count[t[i]]++ }
  END { for (k in count) printf "table %s differs in %d files\n", name[k + 1], count[k] }' "$work/results" | sort
awk '!$1 { $1 = ""; $2 = ""; print "differs:" $0 }' "$work/results" | head -20
! grep -q '^0 ' "$work/results"
