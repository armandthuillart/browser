#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
clang++ -std=c++20 -fobjc-arc -framework Foundation -I ArcCore/tests/fakes \
  ArcCore/tests/page_questions_test.mm -o "$ARC_FARM_OUT/page-questions-test"
"$ARC_FARM_OUT/page-questions-test"
