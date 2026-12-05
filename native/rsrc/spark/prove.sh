#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p obj/release
gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --prover=cvc5,z3 --proof=per_check:all --timeout=0 --steps=30000 --report=fail --warnings=error --proof-warnings=on "$@" >obj/release/prove_smt.log 2>&1 || { cat obj/release/prove_smt.log; exit 1; }
exec gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --prover=altergo --timeout=0 --steps=100000 --report=fail --checks-as-errors=on --warnings=error --proof-warnings=on --assumptions "$@"
