#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
self=$(basename "$0")
pinned=$(cat <<'PINNED'
  gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --proof=per_check:all --counterexamples=off --timeout=0 --report=fail --warnings=error "$@"
ulimit -t 600
bounded = ('Valid', 'Invalid', 'Unknown', 'Step limit\nexceeded', 'Out of\nmemory')
                if not attempt['result'].startswith(bounded):
        for check in load(path)['proof']:
            if len(fresh.get(where, [])) != len(old[where]):
            fail('flow analysis leaves %s' % key(check))
            left.add('%s %s\n' % (name, key(check)))
if total != first:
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
pass 3 --prover=z3 --steps=20000 "$@"
pass 4 --prover=altergo --steps=40000 "$@"
pass 5 --prover=cvc5 --steps=20000 "$@"
pass 6 --prover=z3 --steps=40000 "$@"
pass 7 --prover=altergo --steps=80000 "$@"
cat obj/release/proof/left
exit 1
PINNED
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
          src/lw-exports.ads | src/lw-imports.ads) ;;
          *) banned "$file" '(External_Name|\bLink_Name|\bExport\b)' && fail "a foreign name outside src/lw-exports.ads and src/lw-imports.ads" ;;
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
    cp -r "$here/src" "$here/spark.adc" "$here/prove.sh" "$here/labwright_rsrc.gpr" "$copy/tree/"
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
exec python3 -I - "$@" <<'PY'
import json, os, sys
prover = steps = listed = None
for arg in sys.argv[1:]:
    if arg.startswith('--prover='):
        prover = arg.split('=', 1)[1]
    elif arg.startswith('--steps='):
        steps = int(arg.split('=', 1)[1])
    elif arg.startswith('--limit-lines='):
        with open(arg.split('=', 1)[1]) as f:
            listed = set(f.read().split())
wins, failure = os.environ['STUB_WINS'].split(':'), os.environ.get('STUB_FAILURE', 'Step limit\nexceeded')
proved = wins[0] == prover and steps >= int(wins[1])
result = 'Valid' if proved else failure
checks = [('lw-octets.adb', 1, 'Valid'), ('lw-octets.adb', 2, result)]
proof = []
for file, line, outcome in checks:
    where = '%s:%d:1:VC_ASSERT' % (file, line)
    if listed is None or where in listed:
        proof.append({'check_file': file, 'check_line': line, 'check_col': 1, 'file': file, 'line': line, 'col': 1,
                      'rule': 'VC_ASSERT', 'severity': 'info' if outcome == 'Valid' else 'medium',
                      'check_tree': [{'proof_attempts': {prover: {'result': outcome, 'steps': 1, 'time': 0}}}]})
os.makedirs('obj/release/gnatprove', exist_ok=True)
with open('obj/release/gnatprove/lw-octets.spark', 'w') as f:
    json.dump({'flow': [{'severity': 'info'}], 'proof': proof}, f)
PY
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
    cp "$here/prove.sh" "$copy/tree/"
    : >"$copy/tree/src/lw-octets.ads"
    scenarios=$((scenarios + 1))
    out=$(PATH="$copy/bin:$PATH" STUB_WINS=$wins STUB_FAILURE=$failure sh "$copy/tree/prove.sh" 2>&1) && got=0 || got=$?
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
