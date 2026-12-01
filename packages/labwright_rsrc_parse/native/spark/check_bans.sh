#!/bin/sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
self="$(basename "$0")"
config="spark.adc"
project="labwright_rsrc.gpr"
prove="prove.sh"
imports="src/lw-zlib.ads"
exports="src/lw-abi.ads"
wrappers="src/lw-abi.adb"
shim="c/lw_shim.c"
proof_command='exec gnatprove -P labwright_rsrc.gpr -j0 --level=2 --steps=200000 --timeout=120 --report=all --checks-as-errors=on --warnings=error --proof-warnings=on --assumptions "$@"'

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

unsliced() {
  for table in $(grep -E -o '[A-Za-z_]+_Count +: +U64' "$1" | sed -E 's/_Count.*//' | sort -u); do
    flat "$1" | tr -s ' ' |
      sed -E "s/$table \\(0 \\.\\. Last_Of \\(${table}_Count\\)\\)//g; s/${table}_Count//g; s/$table : //g" |
      grep -E -q -e "(^|[^A-Za-z_.])$table([^A-Za-z_]|$)" && return 0
  done
  return 1
}

uncounted() {
  params="$(flat "$1" | tr -s ' ' | grep -E -o ': (in out )?All_[A-Za-z0-9_]+' | wc -l)"
  paired="$(flat "$1" | tr -s ' ' |
    grep -E -o '([A-Za-z_]+) : (in out )?All_[A-Za-z0-9_]+; \1_Count : U64[;)]' | wc -l)"
  [ "$params" -ne "$paired" ]
}

unpinned() {
  spec="$(flat "$1" | tr -s ' ')"
  for pinned in 'Last_Index : constant := Max_Offset - 1;' \
    'function Counted (Count : U64) return Boolean is (Count <= Max_Offset);' \
    'function Last_Of (Count : U64) return I64 is (I64 (Count) - 1) with Pre => Counted (Count);'; do
    printf '%s' "$spec" | grep -q -F -e "$pinned" || return 0
  done
  flat "$2" | tr -s ' ' | grep -q -F -e 'Max_Offset : constant := 2 ** 62;' || return 0
  whole="$(printf '%s' "$spec" | grep -E -o 'subtype All_[A-Za-z0-9_]+ is' | wc -l)"
  ranged="$(printf '%s' "$spec" | grep -E -o 'subtype All_[A-Za-z0-9_]+ is [A-Za-z0-9_.]+ \(0 \.\. Last_Index\);' | wc -l)"
  [ "$whole" -ne "$ranged" ]
}

exported() {
  flat "$1" | tr -s ' ' | grep -E -o 'procedure [A-Za-z_]+ \([^)]*\) with[^;]*External_Name => "[a-z_]+"' |
    sed -E 's/^procedure [A-Za-z_]+ \(([^)]*)\).*External_Name => "([a-z_]+)"$/\2 \1/' |
    sed -E 's/ : [^;]*(;|$)/,/g; s/, */,/g; s/,$//' | tr 'A-Z' 'a-z' | sort
}

declared() {
  flat "$1" | tr -s ' ' | grep -E -o 'extern void lw_spark_[a-z_]+\([^)]*\)' |
    awk '{
      name = $3
      sub(/\(.*/, "", name)
      line = $0
      sub(/^[^(]*\(/, "", line)
      sub(/\)$/, "", line)
      count = split(line, parts, ",")
      names = ""
      for (i = 1; i <= count; i++) {
        part = parts[i]
        sub(/^.*[ *]/, "", part)
        names = names (i > 1 ? "," : "") part
      }
      print name " " names
    }' | sort
}

mismatched() {
  [ "$(exported "$1")" != "$(declared "$2")" ]
}

declares() {
  flat "$1" | tr -s ' ' | sed -E 's/package body [A-Za-z_.]+ is//' |
    grep -E -i -q -e '(^| )is ([^b]|b[^e])' -e '(^|[^A-Za-z_])(renames|declare|generic|new|function|package|type|subtype)([^A-Za-z_]|$)'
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
          "$project" | tests/tests.gpr | tests/oom/oom.gpr | bench/bench.gpr) ;;
          *) fail "$name: a project file beside the library, its tests and its bench" ;;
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
        if [ "$name" != "$imports" ]; then
          banned "$file" '(Import|Interface) *(=>|,|\(|;| with| is)|pragma +(Import|Interface)' &&
            fail "$name: an imported subprogram outside $imports"
        fi
        if [ "$name" != "$imports" ] && [ "$name" != "$exports" ]; then
          banned "$file" '(External_Name|Link_Name|Export *(=>|,|;)|pragma +Export)' &&
            fail "$name: a foreign name outside $imports and $exports"
        fi
        ;;
    esac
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
  [ "$(grep -c -e gnatprove "$root/$prove")" = 1 ] && grep -q -x -F -e "$proof_command" "$root/$prove" ||
    fail "$prove does not run the one pinned proof command"
  [ "$(grep -E -c -i 'Import( *=>|,)' "$root/$imports")" = 3 ] ||
    fail "$imports does not import exactly the three subprograms of the shim"
  flat "$root/$project" | sed -E 's/.*when "checked" =>//; s/end case.*//' | grep -q -e '-gnatp' &&
    fail "$project compiles the checked library without its checks"
  for switch in '"-gnato"' '"-gnatVa"'; do
    flat "$root/$project" | sed -E 's/.*when "checked" =>//; s/end case.*//' | grep -q -e "$switch" ||
      fail "$project compiles the checked library without $switch"
  done
  [ "$(grep -c -e '-gnatp' "$root/$project")" = 1 ] || fail "$project names -gnatp other than for the release library"
  unsliced "$root/$wrappers" && fail "$wrappers uses an array other than through its counted slice"
  declares "$root/$wrappers" && fail "$wrappers declares something beside its exported procedures"
  uncounted "$root/$exports" && fail "$exports has an array parameter that its count does not follow"
  unpinned "$root/$exports" "$root/src/lw.ads" &&
    fail "$exports no longer spans its arrays by the pinned count and last index"
  mismatched "$root/$exports" "$root/$shim" &&
    fail "$shim declares an entry point with other parameters than $exports exports"
  [ "$failures" -eq 0 ]
}

inject() {
  copy="$(mktemp -d)"
  cp -R "$here/src" "$here/c" "$here/tests" "$here/bench" "$here/$config" "$here/$project" "$here/$prove" "$copy"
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
  must_fail src/lw-heap.adb 'pragma Suppress (All_Checks);'
  must_fail src/lw-heap.adb 'pragma Unsuppress (Range_Check);'
  must_fail src/lw-heap.adb 'pragma Assertion_Policy (Ignore);'
  must_fail src/lw-heap.adb 'pragma Assertion_Policy (Pre => Ignore, Post => Ignore);'
  must_fail src/lw-heap.adb 'pragma Check_Policy (Assert, Ignore);'
  must_fail tests/harness.adb 'pragma Assertion_Policy (Ignore);'
  must_fail src/lw-heap.adb 'procedure P with Import, Convention => C, External_Name => "p";'
  must_fail src/lw-heap.adb 'procedure P with Import => True;'
  must_fail src/lw-heap.adb 'pragma Import (C, P, "p");'
  must_fail src/lw-heap.adb 'procedure P with Export, Convention => C;'
  must_fail src/lw-heap.adb 'procedure P with Convention => C, External_Name => "lw_walk";'
  must_fail src/lw-zlib.ads 'procedure P with Import, Convention => C, External_Name => "p";'
  must_fail src/lw-heap.adb 'function To is new Ada.Unchecked_Conversion (U32, I32);'
  must_fail src/lw-heap.adb 'procedure Free is new Ada.Unchecked_Deallocation (Bytes, Bytes_Access);'
  must_fail src/lw-heap.adb "X : U8 with Address => Y'Address;"
  must_fail src/lw-heap.adb "for X'Address use Y;"
  must_fail src/lw-heap.adb 'with System.Storage_Elements;'
  must_fail src/lw-heap.adb "P : access U8 := X'Access;"
  must_fail src/lw-heap.adb 'procedure P with Always_Terminates => False;'
  must_fail src/lw-abi.adb '' '0,/File (0 \.\. Last_Of (File_Count))/s//File/'
  must_fail src/lw-abi.adb '' '0,/Rows (0 \.\. Last_Of (Rows_Count))/s//Rows (0 .. Last_Index)/'
  must_fail src/lw-abi.adb '' '0,/   begin/s//      File_Count : constant U64 := Max_Offset;\n   begin/'
  must_fail src/lw-abi.adb '' '0,/   begin/s//   begin\n      declare\n         Rows_Count : constant U64 := 1;\n      begin\n         null;\n      end;/'
  must_fail src/lw-abi.adb '' '0,/   begin/s//      Whole : All_Bytes renames File;\n   begin/'
  must_fail src/lw-abi.ads '' '0,/File_Count *: U64;/s//File_Length : U64;/'
  must_fail src/lw-abi.ads '' '0,/Rows_Count *: U64;/s//Rows_Count : U32;/'
  must_fail src/lw-abi.ads '' 's/is (I64 (Count) - 1) with/is (I64 (Count)) with/'
  must_fail src/lw-abi.ads '' 's/is (Count <= Max_Offset);/is (True);/'
  must_fail src/lw-abi.ads '' 's/Last_Index : constant := Max_Offset - 1;/Last_Index : constant := Max_Offset;/'
  must_fail src/lw-abi.ads '' '0,/(0 \.\. Last_Index);/s//(1 .. Last_Index);/'
  must_fail src/lw.ads '' 's/Max_Offset : constant := 2 \*\* 62;/Max_Offset : constant := 2 ** 63 - 1;/'
  must_fail c/lw_shim.c '' '0,/void \*rows, uint64_t rows_count,/s//uint64_t rows_count, void *rows,/'
  must_fail c/lw_shim.c '' 's/void \*objects, uint64_t objects_count,/void *bounds, uint64_t objects_count,/'
  must_fail src/lw-abi.ads '' '0,/Inflated_Length : U64;/s//Inflated_Size : U64;/'
  must_fail prove.sh '' 's/--level=2/--level=1/'
  must_fail prove.sh '' 's/--timeout=120/--timeout=1/'
  must_fail prove.sh '' 's/--timeout=120/--timeout=300/'
  must_fail prove.sh '' 's/--steps=200000/--steps=100/'
  must_fail prove.sh '' 's/ --steps=200000//'
  must_fail prove.sh '' 's/--proof-warnings=on/--proof-warnings=off/'
  must_fail prove.sh '' 's/--proof-warnings=on//'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --prover=altergo/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --steps=1/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --memlimit=1/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 -u lw.ads/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --limit-subp=lw-heap.adb:1/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --replay/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --output-msg-only/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 --function-sandboxing=off/'
  must_fail prove.sh '' 's/ --level=2/ --level=2 -A=proof-warnings/'
  must_fail prove.sh '' 's/"\$@"/--mode=check_all "$@"/'
  must_fail prove.sh 'gnatprove -P labwright_rsrc.gpr --level=2 --steps=200000 --timeout=120'
  must_fail tests/tests.gpr 'gnatprove -P x.gpr --prover=altergo'
  must_fail labwright_rsrc.gpr '' 's/"-g", "-gnato"/"-g", "-gnatp", "-gnato"/'
  must_fail labwright_rsrc.gpr '' 's/"-gnato", "-gnatVa"/"-gnato"/'
  must_fail labwright_rsrc.gpr '' 's/Ada_Common := (/Ada_Common := ("-gnatp", /'
  must_fail labwright_rsrc.gpr '' 's/package Builder is/for Excluded_Source_Files use ("lw-heap.adb"); package Builder is/'
  must_fail labwright_rsrc.gpr '' 's/package Builder is/for Source_Files use ("lw.ads"); package Builder is/'
  must_fail labwright_rsrc.gpr '' 's/package Builder is/for Source_List_File use "sources.txt"; package Builder is/'
  must_fail labwright_rsrc.gpr '' 's/package Builder is/package Naming is for Body ("Lw.Heap") use "other.adb"; end Naming; package Builder is/'
  must_fail labwright_rsrc.gpr '' 's/package Builder is/for Externally_Built use "true"; package Builder is/'
  stray_file other.gpr 'project Other is end Other;'
  stray_file src/other.gpr 'project Other extends "../labwright_rsrc.gpr" is end Other;'
  stray_file gnat.adc 'pragma Suppress (All_Checks);'
  stray_file src/gnat.adc 'pragma Warnings (Off);'
  stray_source extra
  stray_source src/extra
  echo "check_bans: self test passed"
}

stray_file() {
  copy="$(mktemp -d)"
  cp -R "$here/src" "$here/c" "$here/tests" "$here/bench" "$here/$config" "$here/$project" "$here/$prove" "$copy"
  printf '%s\n' "$2" >"$copy/$1"
  status=0
  check "$copy" >/dev/null || status=$?
  rm -rf "$copy"
  if [ "$status" -eq 0 ]; then
    echo "check_bans: self test: not caught: a file $1"
    exit 1
  fi
}

stray_source() {
  copy="$(mktemp -d)"
  cp -R "$here/src" "$here/c" "$here/tests" "$here/bench" "$here/$config" "$here/$project" "$here/$prove" "$copy"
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
