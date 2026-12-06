#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p obj/release
prove() {
  gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --proof=per_check:all --counterexamples=off --timeout=0 --report=fail --warnings=error --proof-warnings=on "$@"
}
pass() {
  log=obj/release/prove_$1.log
  shift
  prove "$@" >"$log" 2>&1 || { cat "$log"; exit 1; }
}
pass 1 --prover=z3 --steps=300 "$@"
pass 2 --prover=cvc5 --steps=10000 "$@"
pass 3 --prover=z3 --steps=20000 "$@"
prove --prover=altergo --steps=40000 --checks-as-errors=on --assumptions "$@" >obj/release/prove_4.log 2>&1 && { cat obj/release/prove_4.log; exit 0; }
echo "prove.sh: checks are left after the regular passes; every limit is doubled"
pass 5 --prover=cvc5 --steps=20000 "$@"
pass 6 --prover=z3 --steps=40000 "$@"
exec prove --prover=altergo --steps=80000 --checks-as-errors=on --assumptions "$@"
