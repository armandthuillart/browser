#!/bin/bash
# Submit with --display --needs capture, pinned off the user's Mac.
set -euo pipefail
cd "$(dirname "$0")/../.."
bash ArcCore/build.sh 2>&1 | tee "$ARC_FARM_OUT/build.log"
APP="$(cat "$ARC_FARM_OUT/app-path.txt")"
test -x "$APP/Contents/MacOS/ArcCore"
lockf -k -s "${ARC_BUILD_LOCK:-/tmp/arc-build.lock}" clang++ -std=c++20 -fobjc-arc -framework Cocoa -framework QuartzCore \
  ArcCore/tests/layer_host.mm -o "$ARC_FARM_OUT/layer-host"
swift test --package-path ArcCore/Client --scratch-path "$ARC_FARM_OUT/swift" 2>&1 | tee "$ARC_FARM_OUT/swift-tests.log"
SWIFT_BIN="$(swift build --package-path ArcCore/Client --scratch-path "$ARC_FARM_OUT/swift" --show-bin-path)"
python3 -u ArcCore/tests/run.py --app "$APP" --probe "$SWIFT_BIN/ArcCoreProbe" \
  --host "$ARC_FARM_OUT/layer-host" --out "$ARC_FARM_OUT/run"
