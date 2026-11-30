#!/bin/sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
self="$(basename "$0")"
config="spark.adc"
project="labwright_rsrc.gpr"
prove="prove.sh"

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
    if [ "$name" != "$config" ]; then
      banned "$file" 'SPARK_Mode' && fail "$name: SPARK_Mode outside $config"
    fi
    case "$name" in
      *.ads | *.adb)
        case "$name" in
          src/generated/*/* | tests/*/*) fail "$name: Ada source outside the source directories" ;;
          src/generated/* | tests/*) ;;
          src/*/*) fail "$name: Ada source outside the source directories" ;;
          src/*) ;;
          *) fail "$name: Ada source outside the source directories" ;;
        esac
        ;;
    esac
  done
  [ "$(flat "$root/$config" | tr -s ' ' | sed 's/^ //; s/ $//')" = "pragma SPARK_Mode (On);" ] ||
    fail "$config is not the single pragma SPARK_Mode (On)"
  banned "$root/$project" "for +Global_Configuration_Pragmas +use +\"$config\" *;" ||
    fail "$project does not name $config as its configuration pragmas"
  banned "$root/$project" 'for +Source_Dirs +use +\("src", *"src/generated", *"c"\) *;' ||
    fail "$project does not build src and src/generated"
  banned "$root/$project" '(package +Prove|Local_Configuration_Pragmas|Excluded_Source)' &&
    fail "$project overrides the proof or the configuration of a unit"
  for switch in '--level=2' '--timeout=30' '--checks-as-errors=on' '--warnings=error'; do
    grep -q -e "$switch" "$root/$prove" || fail "$prove lacks $switch"
  done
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
  inject src/lw.ads '' || {
    echo "check_bans: self test: an unchanged copy fails"
    exit 1
  }
  must_fail src/lw.ads 'pragma Assume (True);'
  must_fail src/lw.ads 'pragma  ASSUME(False);'
  must_fail src/lw-heap.adb 'pragma SPARK_Mode (Off);'
  must_fail src/lw-heap.adb 'pragma Spark_Mode(off);'
  must_fail src/lw-heap.adb 'procedure P with SPARK_Mode => Off;'
  must_fail src/lw-heap.adb 'procedure P with
     SPARK_Mode
       =>
     Off;'
  must_fail src/lw-heap.adb 'pragma SPARK_Mode (On);'
  must_fail src/lw-heap.adb 'pragma Annotate (GNATprove, False_Positive, "x", "y");'
  must_fail src/lw-heap.adb 'pragma Annotate
     (gnatprove, Intentional, "x", "y");'
  must_fail src/lw-heap.adb 'procedure P with Annotate => (GNATprove, Always_Return);'
  must_fail src/lw-heap.adb 'pragma Warnings (Off);'
  must_fail src/lw-heap.adb 'pragma Warnings (GNATprove, Off, "x");'
  must_fail src/lw-heap.adb 'procedure P with Annotate => (GNATprove, Skip_Proof);'
  must_fail src/lw-heap.adb 'pragma Annotate (Xcov, Skip_Flow_And_Proof);'
  must_fail src/lw.ads 'Skip_Proof'
  must_fail src/lw.ads 'Skip_Flow_And_Proof'
  must_fail tests/harness.adb 'pragma Assume (True);'
  must_fail prove.sh 'gnatprove -P labwright_rsrc.gpr --mode=check'
  must_fail prove.sh 'gnatprove -P labwright_rsrc.gpr --mode=check_all'
  must_fail prove.sh 'gnatprove -P labwright_rsrc.gpr --mode=flow'
  must_fail prove.sh 'gnatprove -P labwright_rsrc.gpr --no-subprojects'
  must_fail prove.sh '' 's/--level=2/--level=0/'
  must_fail prove.sh '' 's/--checks-as-errors=on//'
  must_fail prove.sh '' 's/--warnings=error/--warnings=continue/'
  must_fail spark.adc 'pragma SPARK_Mode (Off);'
  must_fail spark.adc '' 's/On/Auto/'
  must_fail labwright_rsrc.gpr '' '/Global_Configuration_Pragmas/d'
  must_fail labwright_rsrc.gpr '' 's/"spark.adc"/"other.adc"/'
  must_fail labwright_rsrc.gpr '' 's/package Builder is/package Prove is for Proof_Switches ("Ada") use ("--level=0"); end Prove; package Builder is/'
  must_fail labwright_rsrc.gpr '' 's/"src", "src\/generated", "c"/"src", "c"/'
  stray_source extra
  stray_source src/extra
  echo "check_bans: self test passed"
}

stray_source() {
  copy="$(mktemp -d)"
  cp -R "$here/src" "$here/tests" "$here/$config" "$here/$project" "$here/$prove" "$copy"
  mkdir "$copy/$1"
  printf 'package Extra is\nend Extra;\n' >"$copy/$1/extra.ads"
  status=0
  check "$copy" >/dev/null || status=$?
  rm -rf "$copy"
  if [ "$status" -eq 0 ]; then
    echo "check_bans: self test: not caught: an Ada source in $1"
    exit 1
  fi
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
else
  check "${1:-$here}"
fi
