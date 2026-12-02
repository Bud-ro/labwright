#!/bin/sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
self="$(basename "$0")"
config="spark.adc"
project="cells.gpr"
prove="prove.sh"
proof_command='exec gnatprove -P cells.gpr -j0 --level=2 --steps=200000 --timeout=120 --report=all --checks-as-errors=on --warnings=error --proof-warnings=on --assumptions "$@"'

sources() {
  find "$1" \( -name obj -o -name lib -o -name alire -o -name .claude \) -prune -o -type f \
    \( -name '*.ads' -o -name '*.adb' -o -name '*.gpr' -o -name '*.adc' -o -name '*.sh' \) ! -name "$self" -print
}

flat() {
  tr '\n\t\r' '   ' <"$1"
}

banned() {
  flat "$1" | grep -E -i -q -e "$2"
}

banned_beyond() {
  flat "$1" | sed -E "s/$2//g" | grep -E -i -q -e "$3"
}

check() {
  root="$1"
  failures=0
  fail() {
    echo "check_bans: $1"
    failures=$((failures + 1))
  }
  for file in $(sources "$root"); do
    name="${file#"$root"/}"
    banned "$file" 'pragma +Assume' && fail "$name: pragma Assume"
    banned "$file" 'Annotate *(=> *)?\( *GNATprove' && fail "$name: Annotate (GNATprove, ...)"
    banned "$file" '(pragma +Warnings|Warnings *=>)' && fail "$name: pragma Warnings"
    banned "$file" 'Skip_(Flow_And_)?Proof' && fail "$name: Skip_Proof or Skip_Flow_And_Proof"
    banned "$file" 'SPARK_Mode *(=> *Off|\( *Off *\))' && fail "$name: SPARK_Mode Off"
    banned "$file" '(--mode *= *(check|flow|stone|bronze)|--no-[a-z]|--proof-warnings *= *off|--checks-as-errors *= *off)' &&
      fail "$name: a switch that weakens the proof"
    banned "$file" '(Assertion_Policy|Check_Policy)' && fail "$name: an assertion or check policy"
    banned "$file" 'Always_Terminates *=> *False' && fail "$name: Always_Terminates => False"
    banned_beyond "$file" '--level=2|--steps=200000|--timeout=120' \
      '(--level|--timeout|--prover|--steps|--memlimit|--limit-|--proof *=|--replay|--output-msg-only|--function-sandboxing|--subdirs|-[AD] *=|--RTS)' &&
      fail "$name: a switch that weakens the proof"
    if [ "$name" != "$config" ]; then
      banned "$file" 'SPARK_Mode' && fail "$name: SPARK_Mode outside $config"
    fi
    case "$name" in
      *.gpr)
        case "$name" in
          "$project" | tests/tests.gpr) ;;
          *) fail "$name: a project file beside the spike and its tests" ;;
        esac
        banned "$file" '(Source_Files|Source_List_File|Excluded_|Locally_Removed|Ignore_Source_Sub_Dirs|package +Naming|extends|Externally_Built|package +Prove|Local_Configuration_Pragmas)' &&
          fail "$name: a project that excludes, renames or exempts sources"
        ;;
      *.adc)
        [ "$name" = "$config" ] || fail "$name: a configuration pragma file beside $config"
        ;;
      src/*)
        banned "$file" 'pragma +(Suppress|Unsuppress)' && fail "$name: pragma Suppress or Unsuppress"
        banned "$file" \
          "(Unchecked_|'Address|Address *=>|Storage_Elements|Address_To_Access|for +[A-Za-z_.]+'Address|'Access)" &&
          fail "$name: an unchecked conversion, an address or an access"
        banned "$file" '(Import|Interface) *(=>|,|\(|;| with| is)|pragma +(Import|Interface)' &&
          fail "$name: an imported subprogram"
        banned "$file" '(External_Name|Link_Name|Export *(=>|,|;)|pragma +Export)' && fail "$name: a foreign name"
        ;;
    esac
    case "$name" in
      *.ads | *.adb)
        case "$name" in
          src/*/* | tests/*/*) fail "$name: Ada source outside the source directories" ;;
          src/* | tests/*) ;;
          *) fail "$name: Ada source outside the source directories" ;;
        esac
        ;;
    esac
  done
  [ "$(flat "$root/$config" | tr -s ' ' | sed 's/^ //; s/ $//')" = "pragma SPARK_Mode (On);" ] ||
    fail "$config is not the single pragma SPARK_Mode (On)"
  banned "$root/$project" "for +Global_Configuration_Pragmas +use +\"$config\" *;" ||
    fail "$project does not name $config as its configuration pragmas"
  banned "$root/$project" 'for +Source_Dirs +use +\("src"\) *;' ||
    fail "$project does not build src"
  [ "$(grep -c -e gnatprove "$root/$prove")" = 1 ] && grep -q -x -F -e "$proof_command" "$root/$prove" ||
    fail "$prove does not run the one pinned proof command"
  flat "$root/$project" | sed -E 's/.*when "checked" =>//; s/end case.*//' | grep -q -e '-gnatp' &&
    fail "$project compiles the checked library without its checks"
  for switch in '"-gnato"' '"-gnatVa"'; do
    flat "$root/$project" | sed -E 's/.*when "checked" =>//; s/end case.*//' | grep -q -e "$switch" ||
      fail "$project compiles the checked library without $switch"
  done
  [ "$(grep -c -e '-gnatp' "$root/$project")" = 1 ] || fail "$project names -gnatp other than for the release library"
  [ "$failures" -eq 0 ]
}

inject() {
  copy="$(mktemp -d)"
  cp -R "$here/src" "$here/tests" "$here/$config" "$here/$project" "$here/$prove" "$copy"
  if [ -n "$2" ]; then
    printf '%s\n' "$2" >>"$copy/$1"
  fi
  if [ -n "${3:-}" ]; then
    sed "$3" "$copy/$1" >"$copy/edited"
    mv "$copy/edited" "$copy/$1"
  fi
  status=0
  check "$copy" >/dev/null || status=$?
  rm -rf "$copy"
  return "$status"
}

must_fail() {
  if inject "$@"; then
    echo "check_bans: self test: not caught: $*"
    exit 1
  fi
}

self_test() {
  inject src/lw-cells.ads '' || {
    echo "check_bans: self test: an unchanged copy fails"
    exit 1
  }
  must_fail src/lw-cells.ads 'pragma Assume (True);'
  must_fail src/lw-images.adb 'pragma SPARK_Mode (Off);'
  must_fail src/lw-images.adb 'procedure P with SPARK_Mode => Off;'
  must_fail src/lw-images.adb 'pragma Annotate (GNATprove, False_Positive, "x", "y");'
  must_fail src/lw-images.adb 'pragma Warnings (Off);'
  must_fail src/lw-images.adb 'procedure P with Annotate => (GNATprove, Skip_Proof);'
  must_fail src/lw-images.adb 'pragma Suppress (All_Checks);'
  must_fail src/lw-images.adb 'pragma Assertion_Policy (Ignore);'
  must_fail src/lw-images.adb 'procedure P with Import, Convention => C, External_Name => "p";'
  must_fail src/lw-images.adb 'function To is new Ada.Unchecked_Conversion (U32, I32);'
  must_fail src/lw-images.adb "P : access U8 := X'Access;"
  must_fail src/lw-images.adb 'procedure P with Always_Terminates => False;'
  must_fail tests/cells_round_trip.adb 'pragma Assume (True);'
  must_fail prove.sh '' 's/--level=2/--level=0/'
  must_fail prove.sh '' 's/--steps=200000/--steps=100/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --prover=altergo/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --limit-subp=lw-images.adb:1/'
  must_fail prove.sh '' 's/--proof-warnings=on/--proof-warnings=off/'
  must_fail spark.adc '' 's/On/Auto/'
  must_fail cells.gpr '' '/Global_Configuration_Pragmas/d'
  must_fail cells.gpr '' 's/package Builder is/for Excluded_Source_Files use ("lw-images.adb"); package Builder is/'
  must_fail cells.gpr '' 's/"-O1", "-g", "-gnato"/"-O1", "-g", "-gnatp", "-gnato"/'
  echo "check_bans: self test passed"
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
else
  check "${1:-$here}"
fi
