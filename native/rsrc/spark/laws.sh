#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
"$here/build.sh"
gprbuild -q -p -P "$here/laws/laws.gpr" -XLW_MODE=release
exec "$here/obj/laws/laws" "$@"
