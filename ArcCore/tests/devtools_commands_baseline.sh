#!/bin/bash
# Compile untouched main sources for the same native F12 regression.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${ARC_FARM_OUT:?}" "${1:?base commit}"
ROOT="$PWD"
SDK="$(python3 -c 'import json,os; d=json.load(open("scripts/cef/release-sdk.json")); print(os.path.expanduser("~/.local/state/arc-spike-cef/owncef-sdk/")+d["sdkKey"]+"/"+d["distribution"])')"
rsync -a --exclude .rsync-partial "$SDK/" "$ARC_FARM_OUT/sdk/"
mkdir -p "$ARC_FARM_OUT/baseline-source"
git archive "$1" ArcCore scripts/cef | tar -x -C "$ARC_FARM_OUT/baseline-source"
export ARC_CEF_DIR="$ARC_FARM_OUT/sdk"
export ARCCORE_BUILD_DIR="$ARC_FARM_OUT/baseline-build"
export ARC_CEF_API_VERSION=999999
cd "$ARC_FARM_OUT/baseline-source"
bash ArcCore/build.sh > "$ARC_FARM_OUT/core-app.txt"
cd "$ROOT"
python3 ArcCore/tests/devtools_accelerator.py "$(cat "$ARC_FARM_OUT/core-app.txt")/Contents/MacOS/ArcCore" --expect-crash
