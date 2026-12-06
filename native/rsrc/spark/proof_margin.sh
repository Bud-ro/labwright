#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
share_percent=${LW_PROOF_SHARE_PERCENT:-50}
listed=${LW_PROOF_LISTED:-20}
results="$here/obj/release/proof"
ls "$results"/*.spark >/dev/null 2>&1 || {
  echo "proof_margin: no proof results in $results; run prove.sh first"
  exit 1
}
"${ZIG:-zig}" build-exe -O ReleaseSafe --cache-dir "${ZIG_LOCAL_CACHE_DIR:-$here/obj/zig-cache}" -femit-bin="$here/obj/proof_tool" "$here/tool/proof_tool.zig"
exec "$here/obj/proof_tool" margin "$results" "$here/prove.sh" "$share_percent" "$listed"
