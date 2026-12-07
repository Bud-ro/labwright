#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p obj/release
"${ZIG:-zig}" build-exe -O ReleaseSafe --cache-dir "${ZIG_LOCAL_CACHE_DIR:-obj/zig-cache}" -femit-bin=obj/proof_tool tool/proof_tool.zig
ulimit -t 600
for source in "$@"; do
  case "$source" in
    *.ads | *.adb)
      unit=$(basename "$source" | sed 's/\.ad[sb]$//')
      rm -rf obj/release/gnatprove/"$unit".* obj/release/gnatprove/ada___"$(printf '%s' "$unit" | sed 's/-/__/g')"__*
      ;;
  esac
done
prove() {
  gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --proof=per_check:all --counterexamples=off --timeout=0 --report=fail --warnings=error "$@"
}
tally() {
  obj/proof_tool tally "$1" obj/release/gnatprove obj/release/proof
}
pass() {
  n=$1
  shift
  if [ "$n" -eq 1 ]; then
    set -- --proof-warnings=on --proof-warnings-timeout=600 "$@"
  else
    set -- --proof-warnings=off --limit-lines="$PWD/obj/release/proof/lines" "$@"
  fi
  prove "$@" >obj/release/prove_"$n".log 2>&1 || { cat obj/release/prove_"$n".log; exit 1; }
  tally "$n"
  [ -s obj/release/proof/left ] || exit 0
}
pass 1 --prover=z3 --steps=1000 "$@"
pass 2 --prover=cvc5 --steps=10000 "$@"
pass 3 --prover=altergo --steps=40000 "$@"
pass 4 --prover=z3 --steps=20000 "$@"
echo "prove.sh: checks are left after the regular passes; every limit is doubled"
pass 5 --prover=cvc5 --steps=20000 "$@"
pass 6 --prover=altergo --steps=80000 "$@"
pass 7 --prover=z3 --steps=40000 "$@"
cat obj/release/proof/left
exit 1
