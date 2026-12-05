#!/bin/bash
# Quit with a page playing, audio service in process and out, against the
# pinned release SDK (audio_shutdown.py). Both are expected to exit cleanly;
# ARC_AUDIO_EXPECT=crash for a variant meant to reproduce reports 1230-1418.
set -uo pipefail
cd "$(dirname "$0")/../.."
: "${ARC_FARM_OUT:?}"
export ARC_CEF_DIR="$(python3 -c 'import json,os; d=json.load(open("scripts/cef/release-sdk.json")); print(os.path.expanduser("~/.local/state/arc-spike-cef/owncef-sdk/")+d["sdkKey"]+"/"+d["distribution"])')"
rsync -a --exclude .rsync-partial "$ARC_CEF_DIR/" "$ARC_FARM_OUT/sdk/" || exit 1
export ARC_CEF_DIR="$ARC_FARM_OUT/sdk"
export ARCCORE_BUILD_DIR="$ARC_FARM_OUT/core-build"
export ARC_CEF_API_VERSION=999999
bash ArcCore/build.sh 2>&1 | tee "$ARC_FARM_OUT/core-build.log" | tail -5 || exit 1
APP="$(cat "$ARC_FARM_OUT/app-path.txt" 2>/dev/null || tail -1 "$ARC_FARM_OUT/core-build.log")"
HELPER="$APP/Contents/MacOS/ArcCore"
test -x "$HELPER" || { echo "no helper at $HELPER" >&2; exit 1; }
status=0
python3 -u ArcCore/tests/audio_shutdown.py "$HELPER" --expect "${ARC_AUDIO_EXPECT:-clean}" || status=1
python3 -u ArcCore/tests/audio_shutdown.py "$HELPER" --out-of-process --expect clean || status=1
exit $status
