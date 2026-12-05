#!/bin/bash
# A permission element clicked and every question answered yes, against the
# pinned release SDK (permission_element.py). ARC_PERM_EXPECT=crash for the
# ArcCore of 2b26972ae (reports 623-1550; farm 490082aa on m2), clean since.
set -uo pipefail
cd "$(dirname "$0")/../.."
: "${ARC_FARM_OUT:?}"
export ARC_CEF_DIR="${ARC_CEF_DIR:-$(python3 -c 'import json,os; d=json.load(open("scripts/cef/release-sdk.json")); print(os.path.expanduser("~/.local/state/arc-spike-cef/owncef-sdk/")+d["sdkKey"]+"/"+d["distribution"])')}"
rsync -a --exclude .rsync-partial "$ARC_CEF_DIR/" "$ARC_FARM_OUT/sdk/" || exit 1
export ARC_CEF_DIR="$ARC_FARM_OUT/sdk"
export ARCCORE_BUILD_DIR="$ARC_FARM_OUT/core-build"
export ARC_CEF_API_VERSION=999999
bash ArcCore/build.sh 2>&1 | tee "$ARC_FARM_OUT/core-build.log" | tail -5 || exit 1
APP="$(cat "$ARC_FARM_OUT/app-path.txt" 2>/dev/null || tail -1 "$ARC_FARM_OUT/core-build.log")"
HELPER="$APP/Contents/MacOS/ArcCore"
test -x "$HELPER" || { echo "no helper at $HELPER" >&2; exit 1; }
status=0
for element in geolocation usermedia; do
  python3 -u ArcCore/tests/permission_element.py "$HELPER" --element "$element" --expect "${ARC_PERM_EXPECT:-crash}" || status=1
done
exit $status
