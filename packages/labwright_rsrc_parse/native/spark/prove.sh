#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec gnatprove -P labwright_rsrc.gpr -j8 --level=2 --timeout=30 --report=all --checks-as-errors=on --warnings=error --assumptions "$@"
