#!/bin/bash
# A renderer started after Update.Swap set the running bundle aside
# (bundle_moved.py): the 0.46.26 helper (2b26972ae), then this tree's.
set -uo pipefail
cd "$(dirname "$0")/../.."
: "${ARC_FARM_OUT:?}"
BASE=2b26972ae
SDK="$(python3 -c 'import json,os; d=json.load(open("scripts/cef/release-sdk.json")); print(os.path.expanduser("~/.local/state/arc-spike-cef/owncef-sdk/")+os.environ.get("ARC_MOVED_SDK", d["sdkKey"])+"/"+d["distribution"])')"
rsync -a --exclude .rsync-partial "$SDK/" "$ARC_FARM_OUT/sdk/" || exit 1
export ARC_CEF_DIR="$ARC_FARM_OUT/sdk" ARC_CEF_API_VERSION=999999
helper() { # tree variant -> helper path
  ( cd "$1" && ARC_FARM_OUT="$ARC_FARM_OUT/$2" ARCCORE_BUILD_DIR="$ARC_FARM_OUT/build-$2" bash ArcCore/build.sh ) \
    > "$ARC_FARM_OUT/$2-build.log" 2>&1 || { tail -20 "$ARC_FARM_OUT/$2-build.log" >&2; return 1; }
  echo "$(cat "$ARC_FARM_OUT/$2/app-path.txt" 2>/dev/null || tail -1 "$ARC_FARM_OUT/$2-build.log")/Contents/MacOS/ArcCore"
}
mkdir -p "$ARC_FARM_OUT/base-tree" "$ARC_FARM_OUT/before" "$ARC_FARM_OUT/after"
git archive "$BASE" ArcCore scripts/cef | tar -x -C "$ARC_FARM_OUT/base-tree"
status=0
if [ "${ARC_MOVED_ONLY:-}" != after ]; then
  BEFORE="$(helper "$ARC_FARM_OUT/base-tree" before)" || exit 1
  python3 -u ArcCore/tests/bundle_moved.py "$BEFORE" --expect-failure || status=1
fi
AFTER="$(helper "$PWD" after)" || exit 1
python3 -u ArcCore/tests/bundle_moved.py "$AFTER" || status=1
exit $status
