#!/bin/bash
# Page pictures whose renderer goes mid-copy, against the pinned release SDK
# (snapshot_renderer_gone.py). Crashes on an SDK without cef-patches/0106
# (reports 1084-1552); clean with it. ARC_CEF_DIR picks another SDK.
set -uo pipefail
cd "$(dirname "$0")/../.."
: "${ARC_FARM_OUT:?}"
source ArcCore/tests/release_core_app.sh || exit 1
python3 -u ArcCore/tests/snapshot_renderer_gone.py "$APP/Contents/MacOS/ArcCore" --rounds "${ARC_SNAPSHOT_ROUNDS:-60}"
