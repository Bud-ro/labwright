#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec gnatprove -P labwright_rsrc.gpr -j0 --level=2 --steps=200000 --timeout=120 --report=all --checks-as-errors=on --warnings=error --proof-warnings=on --assumptions "$@"
