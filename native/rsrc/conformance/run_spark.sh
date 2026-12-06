#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
spark="$here/../spark"
cc=${CC:-cc}
mode=${LW_MODE:-release}
LW_MODE="$mode" "$spark/build.sh"
runtime=""
if [ "$mode" = checked ]; then
  runtime="$(dirname "$(gcc -print-libgcc-file-name)")/adalib/libgnat.a"
fi
"$cc" -std=c11 -O2 -Wall -Wextra -Werror -I"$here/../include" "${LW_CONFORMANCE:-$here/conformance.c}" "$spark/lib/liblabwright_rsrc_$mode.a" $runtime -ldeflate -o "$spark/obj/conformance_$mode"
exec "$spark/obj/conformance_$mode" "$@"
