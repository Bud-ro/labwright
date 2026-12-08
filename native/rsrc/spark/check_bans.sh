#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
self=$(basename "$0")
pinned=$(cat <<'PINNED'
  gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --proof=per_check:all --counterexamples=off --timeout=0 --report=fail --warnings=error "$@"
ulimit -t 600
      rm -rf obj/release/gnatprove/"$unit".* obj/release/gnatprove/ada___"$(printf '%s' "$unit" | sed 's/-/__/g')"__*
"${ZIG:-zig}" build-exe -O ReleaseSafe --cache-dir "${ZIG_LOCAL_CACHE_DIR:-obj/zig-cache}" -femit-bin=obj/proof_tool tool/proof_tool.zig
  obj/proof_tool tally "$1" obj/release/gnatprove obj/release/proof
  if [ "$n" -eq 1 ]; then
    set -- --proof-warnings=on --proof-warnings-timeout=600 "$@"
  else
    set -- --proof-warnings=off --limit-lines="$PWD/obj/release/proof/lines" "$@"
  fi
  prove "$@" >obj/release/prove_"$n".log 2>&1 || { cat obj/release/prove_"$n".log; exit 1; }
  tally "$n"
  [ -s obj/release/proof/left ] || exit 0
pass 1 --prover=z3 --steps=1000 "$@"
pass 2 --prover=cvc5 --steps=10000 "$@"
pass 3 --prover=altergo --steps=40000 "$@"
pass 4 --prover=z3 --steps=20000 "$@"
pass 5 --prover=cvc5 --steps=20000 "$@"
pass 6 --prover=altergo --steps=80000 "$@"
pass 7 --prover=z3 --steps=40000 "$@"
cat obj/release/proof/left
exit 1
PINNED
)
tallied=$(cat <<'TALLIED'
const bounded = [_][]const u8{ "Valid", "Invalid", "Unknown", "Step limit\nexceeded", "Out of\nmemory" };
                        if (std.mem.startsWith(u8, a.result, b)) break true;
                        self.fail("{s} ended with \"{s}\" on {s}", .{ a.prover, shown, try key(gpa, check) });
                    if (now != before) self.fail("{s} is reported {d} times, not {d}", .{ where, now, before });
                if (!std.mem.eql(u8, text(field(check, "severity")), informational)) self.fail("flow analysis leaves {s}", .{try key(gpa, check)});
                    try left.put(gpa, try std.fmt.allocPrint(gpa, "{s} {s}\n", .{ name, try key(gpa, check) }), {});
        if (total != first) self.fail("the record holds {d} checks, not the {d} of the first pass", .{ total, first });
TALLIED
)
limited='    set -- --proof-warnings=off --limit-lines="$PWD/obj/release/proof/lines" "$@"'
flat() {
  case "$1" in
    */prove.sh) grep -v -x -F -e "$limited" "$1" | tr '\n\t\r' '   ' ;;
    *) tr '\n\t\r' '   ' <"$1" ;;
  esac
}

banned() {
  flat "$1" | grep -E -i -q -e "$2"
}

check() {
  root=$1
  failures=0
  for file in $(find "$root" \( -name obj -o -name lib \) -prune -o -type f \
    \( -name '*.ads' -o -name '*.adb' -o -name '*.gpr' -o -name '*.adc' -o -name '*.sh' \) ! -name "$self" -print); do
    name=${file#"$root"/}
    fail() {
      echo "check_bans: $name: $1"
      failures=$((failures + 1))
    }
    banned "$file" 'pragma +Assume' && fail "pragma Assume"
    banned "$file" 'Annotate *(=> *)?\( *GNATprove' && fail "Annotate (GNATprove, ...)"
    banned "$file" '(pragma +Warnings|Warnings *=>)' && fail "pragma Warnings"
    banned "$file" 'Skip_(Flow_And_)?Proof' && fail "Skip_Proof"
    banned "$file" 'SPARK_Mode *(=> *Off|\( *Off *\))' && fail "SPARK_Mode Off"
    [ "$name" != spark.adc ] && banned "$file" 'SPARK_Mode' && fail "SPARK_Mode outside spark.adc"
    banned "$file" '(Assertion_Policy|Check_Policy)' && fail "an assertion or check policy"
    banned "$file" 'Always_Terminates *=> *False' && fail "Always_Terminates => False"
    banned "$file" '(--mode *= *(check|flow|stone|bronze)|--no-[a-z]|--proof-warnings *= *off|--checks-as-errors *= *off|--replay|--limit-|-u +lw)' &&
      fail "a switch that weakens the proof"
    case "$name" in
      *.gpr)
        banned "$file" '(Source_Files|Source_List_File|Excluded_|Locally_Removed|package +Naming|extends|Externally_Built|package +Prove|Local_Configuration_Pragmas)' &&
          fail "a project that excludes, renames or exempts sources"
        ;;
      src/*)
        banned "$file" 'pragma +(Suppress|Unsuppress)' && fail "pragma Suppress"
        banned "$file" "(Unchecked_|'Address|Address *=>|Storage_Elements|'Access|access +(all|constant)?)" &&
          fail "an unchecked conversion, an address or an access"
        [ "$name" != src/lw-imports.ads ] && banned "$file" '(\bImport\b|pragma +Import|pragma +Interface)' &&
          fail "an imported subprogram outside src/lw-imports.ads"
        case "$name" in
          src/lw-exports.ads | src/lw-imports.ads | src/lw-*_calls.ads | src/lw-constant_caps.ads | src/lw-catalogue.ads) ;;
          *) banned "$file" '(External_Name|\bLink_Name|\bExport\b)' && fail "a foreign name outside src/lw-exports.ads, src/lw-imports.ads and the specs of the exported calls" ;;
        esac
        ;;
    esac
  done
  pinned_ok=1
  while IFS= read -r line; do
    [ "$(grep -c -F -x -e "$line" "$root/prove.sh")" -eq 1 ] || pinned_ok=0
  done <<EOF_PINNED
$pinned
EOF_PINNED
  if [ "$pinned_ok" -ne 1 ] || [ "$(grep -c -e 'gnatprove -' "$root/prove.sh")" -ne 1 ] ||
    [ "$(grep -c -e 'ulimit' "$root/prove.sh")" -ne 1 ] ||
    [ "$(grep -c -e '--prover=' "$root/prove.sh")" -ne "$(printf '%s\n' "$pinned" | grep -c -e '--prover=')" ] ||
    [ "$(grep -c -e '--steps=' "$root/prove.sh")" -ne "$(printf '%s\n' "$pinned" | grep -c -e '--steps=')" ]; then
    echo "check_bans: prove.sh is not the pinned proof command"
    failures=$((failures + 1))
  fi
  tallied_ok=1
  while IFS= read -r line; do
    [ "$(grep -c -F -x -e "$line" "$root/tool/proof_tool.zig")" -eq 1 ] || tallied_ok=0
  done <<EOF_TALLIED
$tallied
EOF_TALLIED
  if [ "$tallied_ok" -ne 1 ]; then
    echo "check_bans: tool/proof_tool.zig is not the pinned tally"
    failures=$((failures + 1))
  fi
  [ "$(cat "$root/spark.adc")" = "pragma SPARK_Mode (On);" ] || {
    echo "check_bans: spark.adc is not the single SPARK_Mode (On) pragma"
    failures=$((failures + 1))
  }
  return "$failures"
}

if [ "${1:-}" = --self-test ]; then
  copy=$(mktemp -d)
  trap 'rm -rf "$copy"' EXIT
  caught=0
  planted=0
  for form in 'pragma Assume (True);' 'pragma Warnings (Off);' 'pragma Annotate (GNATprove, False_Positive, "x", "y");' \
    'pragma SPARK_Mode (Off);' 'pragma Assertion_Policy (Ignore);' 'pragma Suppress (All_Checks);' \
    'X : access Integer;' 'procedure P with Import;'; do
    rm -rf "$copy/tree"
    mkdir -p "$copy/tree"
    cp -r "$here/src" "$here/tool" "$here/spark.adc" "$here/prove.sh" "$here/labwright_rsrc.gpr" "$copy/tree/"
    printf '%s\n' "$form" >>"$copy/tree/src/lw-octets.adb"
    planted=$((planted + 1))
    if (check "$copy/tree" >/dev/null); then
      echo "check_bans: self-test missed: $form"
    else
      caught=$((caught + 1))
    fi
  done
  echo "check_bans: self-test caught $caught of $planted planted forms"
  [ "$caught" -eq "$planted" ]
  mkdir -p "$copy/bin"
  cat >"$copy/bin/gnatprove" <<'STUB'
#!/bin/sh
set -eu
prover=
steps=0
listed=
for arg in "$@"; do
  case "$arg" in
    --prover=*) prover=${arg#--prover=} ;;
    --steps=*) steps=${arg#--steps=} ;;
    --limit-lines=*) listed=${arg#--limit-lines=} ;;
  esac
done
wins_prover=${STUB_WINS%%:*}
wins_steps=${STUB_WINS#*:}
failure=${STUB_FAILURE:-'Step limit
exceeded'}
result=$failure
[ "$wins_prover" = "$prover" ] && [ "$steps" -ge "$wins_steps" ] && result=Valid
json_text() {
  printf '%s' "$1" | awk 'BEGIN { ORS = "" } NR > 1 { print "\\n" } { gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); print }'
}
proof=
for check in 1:Valid "2:$result"; do
  line=${check%%:*}
  outcome=${check#*:}
  where="lw-octets.adb:$line:1:VC_ASSERT"
  if [ -n "$listed" ] && ! grep -q -x -F -e "$where" "$listed"; then
    continue
  fi
  severity=medium
  [ "$outcome" = Valid ] && severity=info
  entry="{\"check_file\": \"lw-octets.adb\", \"check_line\": $line, \"check_col\": 1, \"file\": \"lw-octets.adb\", \"line\": $line, \"col\": 1, \"rule\": \"VC_ASSERT\", \"severity\": \"$severity\", \"check_tree\": [{\"proof_attempts\": {\"$prover\": {\"result\": \"$(json_text "$outcome")\", \"steps\": 1, \"time\": 0}}}]}"
  proof=${proof:+$proof, }$entry
done
mkdir -p obj/release/gnatprove
printf '{"flow": [{"severity": "info"}], "proof": [%s]}\n' "$proof" >obj/release/gnatprove/lw-octets.spark
STUB
  chmod +x "$copy/bin/gnatprove"
  passed=0
  scenarios=0
  for scenario in 'z3:1000 0 every check is proved (3 checks)' 'altergo:40000 0 every check is proved (3 checks)' \
    'cvc5:20000 0 every limit is doubled' 'none:0 1 lw-octets.adb:2:1:VC_ASSERT' \
    'altergo:40000 1 High failure (signaled)'; do
    set -- $scenario
    wins=$1
    status=$2
    shift 2
    expected=$*
    failure='Step limit
exceeded'
    [ "$expected" = 'High failure (signaled)' ] && failure=$expected
    rm -rf "$copy/tree"
    mkdir -p "$copy/tree/src"
    cp -r "$here/prove.sh" "$here/tool" "$copy/tree/"
    : >"$copy/tree/src/lw-octets.ads"
    scenarios=$((scenarios + 1))
    out=$(PATH="$copy/bin:$PATH" ZIG_LOCAL_CACHE_DIR="$copy/zig-cache" STUB_WINS=$wins STUB_FAILURE=$failure sh "$copy/tree/prove.sh" 2>&1) && got=0 || got=$?
    if [ "$got" -eq "$status" ] && printf '%s\n' "$out" | tr '\n' ' ' | grep -q -F -e "$expected"; then
      passed=$((passed + 1))
    else
      echo "check_bans: self-test: prove.sh with $wins exited $got: $out"
    fi
  done
  echo "check_bans: self-test ran prove.sh through $passed of $scenarios scripted outcomes"
  [ "$passed" -eq "$scenarios" ]
  exit
fi

if check "$here"; then
  echo "check_bans: clean"
else
  exit 1
fi
