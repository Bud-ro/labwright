#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
self=$(basename "$0")
pinned=$(cat <<'PINNED'
  gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --proof=per_check:all --counterexamples=off --timeout=0 --report=fail --warnings=error --proof-warnings=on "$@"
  prove "$@" >"$log" 2>&1 || { cat "$log"; exit 1; }
pass 1 --prover=z3 --steps=300 "$@"
pass 2 --prover=cvc5 --steps=10000 "$@"
pass 3 --prover=z3 --steps=20000 "$@"
prove --prover=altergo --steps=40000 --checks-as-errors=on --assumptions "$@" >obj/release/prove_4.log 2>&1 && { cat obj/release/prove_4.log; exit 0; }
pass 5 --prover=cvc5 --steps=20000 "$@"
pass 6 --prover=z3 --steps=40000 "$@"
exec prove --prover=altergo --steps=80000 --checks-as-errors=on --assumptions "$@"
PINNED
)
flat() {
  tr '\n\t\r' '   ' <"$1"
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
  if [ "$pinned_ok" -ne 1 ] || [ "$(grep -c gnatprove "$root/prove.sh")" -ne 1 ] ||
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
  exit
fi

if check "$here"; then
  echo "check_bans: clean"
else
  exit 1
fi
