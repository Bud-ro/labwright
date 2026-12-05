#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec gnatprove -P labwright_rsrc.gpr -XLW_MODE=release -j0 --level=2 --report=fail --checks-as-errors=on --warnings=error --proof-warnings=on --assumptions "$@"
