#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
spark="$here/.."
"$spark/compare_catalogues.sh"
"$spark/build.sh"
gprbuild -q -p -P "$here/tests.gpr" -XLW_MODE=release
"$spark/obj/tests/layout"
"$spark/obj/tests/bounds"
"$spark/obj/tests/code_pages"
cc -std=c11 -O1 -g -Wall -Wextra -Werror -I"$spark/../include" "$here/api.c" "$spark/lib/liblabwright_rsrc.a" -ldeflate -o "$spark/obj/tests/api"
"$spark/obj/tests/api"
