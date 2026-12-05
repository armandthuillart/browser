#!/bin/bash
# Compile proof can run in a non-display lane while pixel acceptance waits.
set -euo pipefail
cd "$(dirname "$0")/../.."
bash ArcCore/build.sh 2>&1 | tee "$ARC_FARM_OUT/build.log"
lockf -k -s "${ARC_BUILD_LOCK:-/tmp/arc-build.lock}" clang++ -std=c++20 -fobjc-arc -framework Cocoa -framework QuartzCore \
  ArcCore/tests/layer_host.mm -o "$ARC_FARM_OUT/layer-host"
swift test --package-path ArcCore/Client --scratch-path "$ARC_FARM_OUT/swift" 2>&1 | tee "$ARC_FARM_OUT/swift-tests.log"
clang++ -std=c++20 -O1 ArcCore/tests/shield_engine_test.cc -o "$ARC_FARM_OUT/shield-engine-test"
"$ARC_FARM_OUT/shield-engine-test"
