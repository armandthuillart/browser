#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${ARC_FARM_OUT:?}"
clang++ -std=c++20 ArcCore/tests/devtools_commands_test.cc -o "$ARC_FARM_OUT/devtools-commands-test"
"$ARC_FARM_OUT/devtools-commands-test"
export ARC_CEF_DIR="$(python3 -c 'import json,os; d=json.load(open("scripts/cef/release-sdk.json")); print(os.path.expanduser("~/.local/state/arc-spike-cef/owncef-sdk/")+d["sdkKey"]+"/"+d["distribution"])')"
# A new worker's transferred SDK may contain rsync's staging directory;
# codesign rejects that extra framework content. Keep proof inputs isolated.
rsync -a --exclude .rsync-partial "$ARC_CEF_DIR/" "$ARC_FARM_OUT/sdk/"
export ARC_CEF_DIR="$ARC_FARM_OUT/sdk"
export ARCCORE_BUILD_DIR="$ARC_FARM_OUT/core-build"
export ARC_CEF_API_VERSION=999999
bash ArcCore/build.sh > "$ARC_FARM_OUT/core-app.txt"
python3 ArcCore/tests/devtools_accelerator.py "$(cat "$ARC_FARM_OUT/core-app.txt")/Contents/MacOS/ArcCore"
