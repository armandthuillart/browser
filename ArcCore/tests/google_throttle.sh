#!/bin/bash
# One farm display job: baseline sources, then the changed helper, both signed.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
: "${ARC_FARM_OUT:?Run through farm}"
BASE=077f096955c73070b54726d6062cdf49e1a528f6
mkdir -p "$ARC_FARM_OUT/base-tree" "$ARC_FARM_OUT/before" "$ARC_FARM_OUT/after"
git archive "$BASE" ArcCore scripts/cef | tar -x -C "$ARC_FARM_OUT/base-tree"
(
  cd "$ARC_FARM_OUT/base-tree"
  ARC_FARM_OUT="$ARC_FARM_OUT/before" bash ArcCore/build.sh
)
python3 -u evals/golden/google_throttle.py --app "$(cat "$ARC_FARM_OUT/before/app-path.txt")" --out "$ARC_FARM_OUT/before/probe" --expect-crash
(
  ARC_FARM_OUT="$ARC_FARM_OUT/after" bash ArcCore/build.sh
)
python3 -u evals/golden/google_throttle.py --app "$(cat "$ARC_FARM_OUT/after/app-path.txt")" --out "$ARC_FARM_OUT/after/probe"
