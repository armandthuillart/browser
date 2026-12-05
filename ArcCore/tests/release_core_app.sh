# Sourced by the crash probes from the worktree root: builds ArcCore against
# the pinned release SDK (or ARC_CEF_DIR) into $ARC_FARM_OUT and sets APP.
: "${ARC_FARM_OUT:?}"
if [ -z "${ARC_CEF_DIR:-}" ]; then
  KEY="$(python3 -c 'import json; print(json.load(open("scripts/cef/release-sdk.json"))["sdkKey"])')"
  DIST="$(python3 -c 'import json; print(json.load(open("scripts/cef/release-sdk.json"))["distribution"])')"
  export ARC_CEF_DIR="$HOME/.local/state/arc-spike-cef/owncef-sdk/$KEY/$DIST"
  if [ ! -f "$ARC_CEF_DIR/arc-owncef.json" ]; then
    SOURCE="$(python3 -c 'import json; s=json.load(open("scripts/cef/release-sdk.json"))["source"]; print(s["host"]+":"+s["path"])')"
    mkdir -p "$ARC_CEF_DIR"
    bash ArcCore/cef-patches/fetch-native-artifact.sh "$ARC_CEF_DIR/" "$SOURCE/" || return 1
  fi
fi
export ARC_CEF_API_VERSION=999999
export ARCCORE_BUILD_DIR="${ARCCORE_BUILD_DIR:-$HOME/.local/state/arc-spike-cef/crash-probe-core-$(basename "$(dirname "$ARC_CEF_DIR")")}"
bash ArcCore/build.sh > "$ARC_FARM_OUT/core-build.log" 2>&1 || { tail -40 "$ARC_FARM_OUT/core-build.log"; return 1; }
APP="$(cat "$ARC_FARM_OUT/app-path.txt")"
test -x "$APP/Contents/MacOS/ArcCore" || { echo "no ArcCore in $APP" >&2; return 1; }
echo "CEF $(dwarfdump --uuid "$APP/Contents/Frameworks/Chromium Embedded Framework.framework/Chromium Embedded Framework" | head -1)"
