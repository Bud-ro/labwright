#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
spark="$here/.."
"$spark/build.sh"
gprbuild -q -p -P "$here/tests.gpr" -XLW_MODE=release
"$spark/obj/tests/layout"
"$spark/obj/tests/bounds"
"$spark/obj/tests/code_pages"
cc -std=c11 -O1 -g -Wall -Wextra -Werror -I"$spark/../include" "$here/api.c" "$spark/lib/liblabwright_rsrc.a" -ldeflate -o "$spark/obj/tests/api"
"$spark/obj/tests/api"
gprbuild -q -c -p -P "$spark/labwright_rsrc.gpr" -XLW_MODE=lto
gnat_gcc="$(dirname "$(command -v gnat)")/gcc"
"$gnat_gcc" -flto=auto -Werror=lto-type-mismatch -I"$spark/../include" "$here/api.c" "$spark"/obj/lto/*.o "$spark/obj/release/code_pages.o" -ldeflate -o "$spark/obj/tests/api_lto"
