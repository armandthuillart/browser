#!/bin/zsh
# Construit .build/Search.app (binaire + Info.plist + icône compilée), puis le lance.
set -e
cd "$(dirname "$0")"
swift build -c release
app=.build/Search.app
rm -rf $app && mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp .build/release/Search $app/Contents/MacOS/
cp Info.plist $app/Contents/
xcrun actool Icon.icon --compile $app/Contents/Resources --app-icon Icon \
  --platform macosx --minimum-deployment-target 26.0 \
  --output-partial-info-plist /dev/null > /dev/null
[[ -n $NO_OPEN ]] || open $app
