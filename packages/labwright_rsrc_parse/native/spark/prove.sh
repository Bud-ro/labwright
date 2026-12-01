#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec gnatprove -P labwright_rsrc.gpr -j0 --level=2 --timeout=30 --report=all --checks-as-errors=on --warnings=error --proof-warnings=on --assumptions "$@"
