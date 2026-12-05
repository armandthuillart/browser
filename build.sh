#!/bin/bash
# Assembles a double-clickable .app around the SwiftPM binary, and, when
# asked, the disk image people install it from and the ZIP the updater
# fetches.
#
#   ./build.sh                 arc Dev, the development build, beside arc:
#                                its own bundle id, data and keychain items,
#                                the blueprint icon, never updated
#   ./build.sh release prod    arc itself, the app that ships, without packing it
#   ./build.sh release dmg     + build/arc.dmg, build/arc.zip and
#                                build/appcast.json, signed with Developer ID
#                                if there is one in the keychain
#   ./build.sh release ship    + both notarised, the DMG stapled
#
# Same shape as the one next door: SwiftPM builds the executable, and a macOS
# app bundle is just a folder with a plist and the binary in the right place.
#
# The three files keep the same names from release to release, so the site
# links to them once and the updater reads one address forever. ./release.sh
# is what puts a build on the site: it runs this from a clean copy of HEAD.
#
# "dmg" lays the disk image's window out with dmgbuild, installed into .build
# on first use (Python 3 and a network, once).
#
# What "ship" needs, once:
#   - a Developer ID Application certificate in the login keychain
#     (ARC_SIGN_IDENTITY names it; otherwise the first one found is used)
#   - a notarytool profile: xcrun notarytool store-credentials "arc"
#     (ARC_NOTARY_PROFILE names it; default "arc")
#   - ARC_DOWNLOAD_URL, the https folder the three files are served from.
#     It goes into the bundle as ArcFeed (<folder>/appcast.json), where
#     Updater.feed looks, and into the appcast. Without it the build has no
#     feed and never checks for updates, and no appcast is written.
#
# NOTES.md, next to this script, is what's new: newest release first, each
# ended by a line of ---. A release is a headline, then ADDED, IMPROVED,
# CHANGED and FIXED, each on a line of its own, with a change a line under
# it; the site's changelog draws them so. The top one goes into the appcast.
set -euo pipefail

cd "$(dirname "$0")"
# main is the user's own Mac: switched off, it builds only in a real farm job.
FARM_RUNTIME="$HOME/.local/state/arc-farm/runtime/farm.py"
if [ -f "$FARM_RUNTIME" ]; then /usr/bin/python3 "$FARM_RUNTIME" _may_run_here || exit 1; fi
CONFIG="${1:-release}"
STEP="${2:-app}"
case "$STEP" in prod|dmg|ship) . scripts/release/xcode-env.sh ;; esac
# A disposable launch preview has its own bundle metadata and never enters
# the ordinary dev-app cache, whose key is shared with normal builds.
if [ "$STEP" = app ] && [ "${ARC_LAUNCH_PREVIEW:-}" = 1 ]; then
  export ARC_APP_CACHE=0
fi
# The arc that ships (prod, dmg, ship) is universal, arm64 and x86_64, so it
# also opens on Intel Macs; arc Dev is this Mac's architecture only, as a
# second compile doubles the build. ARC_UNIVERSAL=1 or 0 says otherwise: a
# release publishes its arm64-only build first (ARC_UNIVERSAL=0, with
# ARC_ZIP_ONLY=1 to stop after the notarized ZIP, as no disk image is made
# from it) and the universal build of the same commit and build number after.
if [ -n "${ARC_UNIVERSAL:-}" ]; then UNIVERSAL="$ARC_UNIVERSAL"
elif [ "$STEP" = "app" ]; then UNIVERSAL=0
else UNIVERSAL=1
fi
ARCH_KEY="$(uname -m)"
[ "$UNIVERSAL" != 1 ] || ARCH_KEY="universal"

# An isolated release keychain can be used without changing the login keychain.
# A Mac provisioned for releases keeps it in the search list, so every build
# finds its Developer ID there; left locked, codesign asks for it in a window
# that a headless farm Mac never answers, holding the build lock (m4,
# 2026-10-13). Use and unlock it the way scripts/release/worker.sh does.
RELEASE_PROFILE="$HOME/.config/arc-release/profile.env"
if [ -z "${ARC_SIGN_KEYCHAIN:-}" ] && [ -r "$RELEASE_PROFILE" ]; then
  RELEASE_KEYCHAIN_AUTO=1
  ARC_SIGN_KEYCHAIN="$(sed -n 's/^ARC_SIGN_KEYCHAIN=//p' "$RELEASE_PROFILE" | tr -d "\"'")"
  ARC_RELEASE_PASSWORD_FILE="${ARC_RELEASE_PASSWORD_FILE:-$(sed -n 's/^ARC_RELEASE_PASSWORD_FILE=//p' "$RELEASE_PROFILE" | tr -d "\"'")}"
  if [ ! -f "$ARC_SIGN_KEYCHAIN" ] || [ ! -r "$ARC_RELEASE_PASSWORD_FILE" ]; then
    ARC_SIGN_KEYCHAIN="" ARC_RELEASE_PASSWORD_FILE=""
  fi
fi
SIGN_KEYCHAIN_ARGS=()
IDENTITY_KEYCHAIN_ARGS=()
NOTARY_KEYCHAIN_ARGS=()
if [ -n "${ARC_SIGN_KEYCHAIN:-}" ]; then
  SIGN_KEYCHAIN_ARGS=(--keychain "$ARC_SIGN_KEYCHAIN")
  IDENTITY_KEYCHAIN_ARGS=("$ARC_SIGN_KEYCHAIN")
fi
if [ -n "${ARC_NOTARY_KEYCHAIN:-}" ]; then
  NOTARY_KEYCHAIN_ARGS=(--keychain "$ARC_NOTARY_KEYCHAIN")
fi

# The host keychain may auto-lock while Swift compiles or Apple checks a ZIP.
# Unlock only the dedicated release keychain immediately before using it.
unlock_release_keychain() {
  if [ -n "${ARC_SIGN_KEYCHAIN:-}" ] && [ -n "${ARC_RELEASE_PASSWORD_FILE:-}" ]; then
    security unlock-keychain -p "$(cat "$ARC_RELEASE_PASSWORD_FILE")" "$ARC_SIGN_KEYCHAIN"
  fi
}

# A build that only found the release keychain by itself signs ad hoc when
# it won't open, rather than leave codesign waiting on a password window.
# m4's login session once kept a replaced keychain's old passphrase.
unlock_found_keychain() {
  [ -z "${RELEASE_KEYCHAIN_AUTO:-}" ] && { unlock_release_keychain || exit 1; return 0; }
  unlock_release_keychain 2>/dev/null && return
  echo "release keychain $ARC_SIGN_KEYCHAIN won't unlock; signing ad hoc" >&2
  return 1
}

. scripts/runs/power.sh
arc_route_on_battery ./build.sh "$@"
# The Mac's compile lock: the one a farm job is told (ARC_BUILD_LOCK), else
# the one the farm's config names (compile_lock in farm-hosts.json, read by
# ./farm lockpath), so a build started by hand waits its turn with farm jobs
# and the queue's probe sees it.
if [ -z "${ARC_BUILD_LOCK:-}" ]; then
  # The installed farm runtime, else a checkout of the separate farm repository.
  farm_runtime="$HOME/.local/state/arc-farm/runtime"
  [ -f "$farm_runtime/farm.py" ] || farm_runtime="${FARM_HOME:-$HOME/Documents/GitHub/farm}/runtime"
  ARC_BUILD_LOCK="$(python3 "$farm_runtime/farm.py" lockpath 2>/dev/null)" || ARC_BUILD_LOCK=""
  case "$ARC_BUILD_LOCK" in /*.lock) ;; *) ARC_BUILD_LOCK=/tmp/arc-build.lock ;; esac
fi
export ARC_BUILD_LOCK
# Hold the lock around the whole build and recheck power after queueing.
if [ -z "${ARC_BUILD_LOCK_HELD:-}" ]; then
  mkdir -p build
  # arc Dev whose inputs were already built on this Mac (scripts/runs/
  # build_cache.py app-key: sources, resources, icons, skills, the Dock tile,
  # the package, this script, Xcode, the mode) is copied from the app cache:
  # no compiler, so not the Mac-wide lock either, only this checkout's
  # build/.app.lock against another build writing the same build folder.
  # ARC_APP_CACHE=0 always compiles.
  if [ "$STEP" = "app" ] && [ "${ARC_APP_CACHE:-}" != 0 ] \
    && APP_HIT="$(python3 scripts/runs/build_cache.py app-key "$CONFIG" "$ARCH_KEY" 2>/dev/null)" \
    && python3 scripts/runs/build_cache.py app-valid "$APP_HIT"; then
    exec lockf -k build/.app.lock env ARC_BUILD_LOCK_HELD=app-cache ARC_APP_HIT="$APP_HIT" bash "$0" "$@"
  fi
  if [ -t 2 ] && ! lockf -k -s -t 0 "${ARC_BUILD_LOCK:-/tmp/arc-build.lock}" true 2>/dev/null; then
    echo "Waiting for another arc build on this Mac…" >&2
  fi
  # This checkout's lock first, then the Mac's: the order a cache hit that
  # falls back to compiling takes them too.
  exec lockf -k build/.app.lock lockf -k -s "${ARC_BUILD_LOCK:-/tmp/arc-build.lock}" env ARC_BUILD_LOCK_HELD=1 bash "$0" "$@"
fi
export ARC_BUILD_ACTIVE=1

# How this build ended, for ./runs: what it was, the tree, the session that
# asked and the exit code, a record in ~/Library/Caches/arc-runs/done.
RUN_ARGS="$*"
RUN_STARTED="$(date +%s)"
ran() {
  local rc=$? done="$HOME/Library/Caches/arc-runs/done" ended
  ended="$(date +%s)"
  mkdir -p "$done" 2> /dev/null || return 0
  printf 'pid=%s\nkind=build\nwhat=%s\nwmo=%s\ncwd=%s\nslot=%s\nsession=%s\nstarted=%s\nended=%s\nrc=%s\n' \
    "$$" "$RUN_ARGS" "${ARC_WMO:-}" "$PWD" "${SLOT:-}" \
    "${CLAUDE_CODE_SESSION_ID:-${CODEX_THREAD_ID:-${ARC_SESSION:-}}}" "$RUN_STARTED" "$ended" "$rc" \
    > "$done/$ended-$$.run" 2> /dev/null || true
}
trap ran EXIT
# Two apps from one source, which live side by side on one Mac: arc, the
# one that ships (prod, dmg, ship), and arc Dev, what a plain ./build.sh
# makes. Each has its own bundle id, so its own settings, cookies and
# WebKit stores, and the app keeps its folder and keychain items under its
# own name (Store.name). The executable is arc in both.
NAME="arc"
if [ "$STEP" = "app" ]; then
  DISPLAY_NAME="Arc"
  USER_DISPLAY_NAME="Arc"
  BUNDLE_ID="dev.armand.arcfork.dev"
  if [ "${ARC_LAUNCH_PREVIEW:-}" = 1 ]; then
    BUNDLE_ID="dev.serafim.fast.launcharrival.dev"
  fi
else
  DISPLAY_NAME="arc"
  USER_DISPLAY_NAME="Arc"
  BUNDLE_ID="dev.serafim.fast"
fi
APP="build/$DISPLAY_NAME.app"
VERSION="$(tr -d '[:space:]' < VERSION)"
# A build number that only ever goes up, so the updater can tell newer from
# older without parsing version strings.
# ARC_BUILD_NUMBER fixes it when two builds of one commit have to carry the
# same number (a release's arm64-only and universal halves, release.sh).
BUILD="${ARC_BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
[[ "$BUILD" =~ ^[0-9]{12}$ ]] || { echo "ARC_BUILD_NUMBER ($BUILD) isn't a 12-digit build number" >&2; exit 1; }
# The oldest macOS this runs on, in the plist, and in the appcast so an
# older Mac is not handed a build it can't open.
MINIMUM="15.4"

# arc Dev uses SwiftPM's debug compilation plan with -O: optimized, but
# built a file at a time. Do not override release's whole-module plan with
# -no-whole-module-optimization: its dependency map still expects a module
# .d file, which incremental compilation doesn't produce (Swift #70995).
# The separate scratch path also leaves the old, incompatible plan alone.
# arc itself and ARC_WMO=1 ./build.sh keep the normal release/WMO build.
#
# One compile at a time on this Mac, whichever checkout or session asks:
# three at once is three dozen compilers, a machine too hot to use and each
# build slower than waiting its turn. And at most as many jobs as the Mac
# has performance cores (ARC_JOBS to choose), so the window you're in stays
# quick while it builds.
# On a Mac told to keep calm (./runs calm on), fewer: the number in
# ~/.config/arc/jobs.
JOBS="${ARC_JOBS:-$(cat "$HOME/.config/arc/jobs" 2>/dev/null || sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || sysctl -n hw.ncpu)}"
compile() {
  # Fewer when memory is short, decided now that this build has the lock.
  local jobs
  jobs="$(arc_memory_jobs "$JOBS")"
  [ "$jobs" = "$JOBS" ] || echo "memory short: $jobs compilers instead of $JOBS" >&2
  # Farm workers already run one heavy job per host at the host's priority.
  if [ "${ARC_FARM_URGENT:-}" = 1 ] || [ "${ARC_FARM_WORKER:-}" = 1 ]; then
    swift build -j "$jobs" "$@"
  else
    nice -n 10 swift build -j "$jobs" "$@"
  fi
}
# A cache hit (see the lock above) copies the app assembled from these exact
# inputs, before its name, debug flag and signature, and gives it this
# build's number; everything from here to the App Intents metadata is what it
# skips. A miss assembles as always and keeps the app under its key, if the
# inputs didn't change while it compiled.
if [ -n "${ARC_APP_HIT:-}" ]; then
  if ! python3 scripts/runs/build_cache.py app-restore "$ARC_APP_HIT" "$APP" --build "$BUILD"; then
    echo "app cache: ${ARC_APP_HIT:0:12} went away; compiling" >&2
    exec env -u ARC_APP_HIT ARC_APP_CACHE=0 lockf -k -s "${ARC_BUILD_LOCK:-/tmp/arc-build.lock}" env ARC_BUILD_LOCK_HELD=1 bash "$0" "$@"
  fi
  # A dSYM left by an earlier compile here would describe another binary.
  rm -rf "$APP.dSYM"
  echo "app cache: reused the app built from these inputs (${ARC_APP_HIT:0:12})"
else
APP_KEY=""
if [ "$STEP" = "app" ] && [ "${ARC_APP_CACHE:-}" != 0 ]; then
  APP_KEY="$(python3 scripts/runs/build_cache.py app-key "$CONFIG" "$ARCH_KEY" 2>/dev/null || true)"
fi
BUILD_CONFIG="$CONFIG"
if [ "$STEP" = "app" ] && [ "$CONFIG" = "release" ] && [ "${ARC_WMO:-}" != 1 ]; then
  SCRATCH=".build/dev-optimized"
  OTHER_SCRATCH=".build/dev-optimized-other-arch"
  BUILD_CONFIG="debug"
  SWIFT_ARGS=(-Xswiftc -O)
  python3 scripts/runs/build_cache.py prepare-sources "$SCRATCH/source-inputs.json"
  compile -c "$BUILD_CONFIG" --scratch-path "$SCRATCH" "${SWIFT_ARGS[@]}"
  python3 scripts/runs/build_cache.py record-sources "$SCRATCH/source-inputs.json"
else
  SCRATCH=".build"
  OTHER_SCRATCH=".build/other-arch"
  SWIFT_ARGS=()
  SOURCE_MANIFEST="$SCRATCH/source-inputs-$CONFIG.json"
  python3 scripts/runs/build_cache.py prepare-sources "$SOURCE_MANIFEST"
  compile -c "$CONFIG"
  python3 scripts/runs/build_cache.py record-sources "$SOURCE_MANIFEST"
fi
# Swift Build and native SwiftPM use different product layouts. Ask the
# selected engine, so a stale legacy symlink cannot supply an older binary.
BINARY="$(swift build -c "$BUILD_CONFIG" --scratch-path "$SCRATCH" --show-bin-path)/Fast"
# Universal: the other architecture compiled the same way in a scratch path
# of its own, and each executable joined from the two.
if [ "$UNIVERSAL" = 1 ]; then
  if [ "$(uname -m)" = arm64 ]; then OTHER_ARCH=x86_64; else OTHER_ARCH=arm64; fi
  compile -c "$BUILD_CONFIG" --arch "$OTHER_ARCH" --scratch-path "$OTHER_SCRATCH" ${SWIFT_ARGS[@]+"${SWIFT_ARGS[@]}"}
  OTHER_BIN="$(swift build -c "$BUILD_CONFIG" --arch "$OTHER_ARCH" --scratch-path "$OTHER_SCRATCH" --show-bin-path)"
fi
place() { # place PRODUCT DESTINATION
  if [ "$UNIVERSAL" = 1 ]; then
    lipo -create "$(dirname "$BINARY")/$1" "$OTHER_BIN/$1" -output "$2"
  else
    cp "$(dirname "$BINARY")/$1" "$2"
  fi
}

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
place Fast "$APP/Contents/MacOS/$NAME"

# Symbols stay out of the app. The linker leaves every function's name and a
# map back to the source in the binary, 15,000 entries, more than half of
# what the app weighed (6.5 MB of binary, 2.7 without them), and nothing the
# app reads while it runs. They are kept beside the build instead, as a dSYM
# that turns the addresses in a crash report back into names (Console, or
# atos -arch arm64 -o build/arc.app.dSYM/Contents/Resources/DWARF/arc; the
# universal app's dSYM holds both architectures).
if [ "$CONFIG" = "release" ]; then
  rm -rf "$APP.dSYM"
  dsymutil "$APP/Contents/MacOS/$NAME" -o "$APP.dSYM" 2>/dev/null || echo "no dSYM this time" >&2
  strip -x "$APP/Contents/MacOS/$NAME"
fi

# Arc's icons (Icon/Arc): light in the bundle, dark for the Dock at night.
rm -rf "$APP/Contents/Resources/AppIcons" "$APP/Contents/Resources/Assets.car"
mkdir -p "$APP/Contents/Resources/AppIcons"
cp Icon/Arc/Arc.icns "$APP/Contents/Resources/arc.icns"
cp Icon/Arc/Arc-dark.icns "$APP/Contents/Resources/AppIcons/arc-dark.icns"
# The notices the licenses of code inside the app ask to travel with it.
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/Acknowledgements.txt"
# Who issued a card, from its first digits (Bins.swift).
cp Resources/bins.dat "$APP/Contents/Resources/bins.dat"
# Emoji's words, from Unicode CLDR (EmojiMeaning.swift).
cp Resources/emoji.dat "$APP/Contents/Resources/emoji.dat"
# Every emoji in Unicode's order, by part, for Change Icon (IconPicker.swift).
cp Resources/emoji-groups.dat "$APP/Contents/Resources/emoji-groups.dat"
# The hand an update's note is written in (UpdateDoodle.swift).
cp Resources/Caveat.ttf "$APP/Contents/Resources/Caveat.ttf"
mkdir -p "$APP/Contents/Resources/LaunchArrival"
cp Resources/LaunchArrival/Waves.metal Resources/LaunchArrival/arrival-02.m4a "$APP/Contents/Resources/LaunchArrival/"
# The AppleScript dictionary (Scripting.swift), named in the plist below.
cp Resources/Arc.sdef "$APP/Contents/Resources/Arc.sdef"
# Offline source editor for native Developer Tools.
rm -rf "$APP/Contents/Resources/DevTools"
cp -R Resources/DevTools "$APP/Contents/Resources/DevTools"
# The scripts arc puts in pages (PageScript.swift). Without them the app
# would fall back to this checkout's copy, which only the build Mac has.
rm -rf "$APP/Contents/Resources/SettingsIcons"
cp -R Resources/SettingsIcons "$APP/Contents/Resources/SettingsIcons"
rm -rf "$APP/Contents/Resources/PageScripts"
cp -R Resources/PageScripts "$APP/Contents/Resources/PageScripts"
# Native Settings ships English only. Remove translations from older builds.
rm -rf "$APP/Contents/Resources/ja.lproj" "$APP/Contents/Resources/es.lproj"
cp -R Resources/Localization/en.lproj "$APP/Contents/Resources/"
test -s "$APP/Contents/Resources/PageScripts/extension-shims.js"
# Dark Reader's site lists for dark pages (DarkPages.swift, scripts/darkreader-update).
rm -rf "$APP/Contents/Resources/DarkReader"
cp -R Resources/DarkReader "$APP/Contents/Resources/DarkReader"
test -s "$APP/Contents/Resources/DarkReader/dynamic-theme-fixes.config"
# Google's own marks for the welcome's Google step (WelcomeEnd.swift).
cp -R Resources/Google "$APP/Contents/Resources/Google"
# The welcome sample's sites' own favicons (WelcomeSiteMark).
cp -R Resources/Sites "$APP/Contents/Resources/Sites"
# The marks of the sites the shipped Store shelf is for (StoreCatalog.fetchIcons).
rm -rf "$APP/Contents/Resources/StoreIcons"
cp -R Resources/StoreIcons "$APP/Contents/Resources/StoreIcons"
# Each password manager's own extension icon, for the ones not in Arc yet
# (PasswordManagers.swift); an installed one shows the icon it ships.
rm -rf "$APP/Contents/Resources/PasswordManagerIcons"
cp -R Resources/PasswordManagerIcons "$APP/Contents/Resources/PasswordManagerIcons"
# Each plan's app icon (AgentIcons in AgentConnect.swift), so its mark is
# the real one whether or not the app is on this Mac.
rm -rf "$APP/Contents/Resources/AgentIcons"
cp -R Resources/AgentIcons "$APP/Contents/Resources/AgentIcons"
# What agents know about sites before they get there (Skills.swift): a
# folder per skill, each a SKILL.md.
rm -rf "$APP/Contents/Resources/skills"
cp -R Skills "$APP/Contents/Resources/skills"

# Mail's Google client (docs/mail.md, Getting the Google keys), from the
# build's environment or ~/.config/arc/google-client.env, into the plist:
# an app opened from the Finder never sees a shell's variables.
if [ -z "${ARC_GOOGLE_CLIENT_ID:-}" ] && [ -f "$HOME/.config/arc/google-client.env" ]; then
  . "$HOME/.config/arc/google-client.env"
fi
GOOGLE_KEYS=""
if [ -n "${ARC_GOOGLE_CLIENT_ID:-}" ]; then
  GOOGLE_KEYS="<key>ARCGoogleClientID</key><string>${ARC_GOOGLE_CLIENT_ID}</string><key>ARCGoogleClientSecret</key><string>${ARC_GOOGLE_CLIENT_SECRET:-}</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$USER_DISPLAY_NAME</string>
  <key>CFBundleDisplayName</key><string>$USER_DISPLAY_NAME</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string></array>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>arc</string>
  <key>LSMinimumSystemVersion</key><string>$MINIMUM</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHumanReadableCopyright</key><string>© 2026 Serafim Korablev · Arc</string>
  <key>NSHighResolutionCapable</key><true/>
  <!-- Scriptable as Arc and Chrome are: windows, tabs, spaces
       (Resources/Arc.sdef, Scripting.swift). -->
  <key>NSAppleScriptEnabled</key><true/>
  <key>OSAScriptingDefinition</key><string>Arc.sdef</string>
  <!-- Owning http and https is what lets macOS offer this app as the default
       browser, and what sends a link clicked in Mail here. -->
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>Web address</string>
      <key>CFBundleURLSchemes</key>
      <array><string>http</string><string>https</string></array>
    </dict>
    <dict>
      <key>CFBundleURLName</key><string>Shared Arc Boost</string>
      <key>CFBundleURLSchemes</key><array><string>arc-boost</string></array>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Web page</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key>
      <array><string>public.html</string><string>public.xhtml</string><string>com.apple.web-internet-location</string></array>
    </dict>
  </array>
  <!-- A browser goes wherever it is pointed, including at http sites and at
       whatever is running on localhost. -->
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsArbitraryLoads</key><true/></dict>
  <!-- A site's notification can say who sent it, their face large and Arc's
       small in the corner, as Messages does: macOS shows it so for an app
       that sends messages (SiteNotices). Without the profile's entitlement
       it is an ordinary notification. -->
  <!-- The page in front, handed off to an iPhone or another Mac signed in to
       the same Apple ID (PageContinuity); the iPhone app lists the same type. -->
  <key>NSUserActivityTypes</key>
  <array><string>INSendMessageIntent</string><string>dev.serafim.fast.page</string><string>NSUserActivityTypeBrowsingWeb</string></array>
  <!-- A browser is asked for these by the pages it shows, not by itself. macOS
       still wants a sentence to put in its own prompt, and touching the APIs
       without one is a crash rather than a refusal. -->
  <key>NSAppleEventsUsageDescription</key>
  <string>To send a message in Messages when you ask an agent to. Arc sends only what you asked for.</string>
  <key>NSCameraUsageDescription</key>
  <string>Websites you visit can ask to use your camera. Arc asks you first, every time, for each site.</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Websites you visit can ask to use your microphone. Arc asks you first, every time, for each site.</string>
  <!-- WebKit registers a .local name for a page's WebRTC connection, as X
       does on load, and macOS asks about the local network then. The name
       keeps this Mac's address from the page; the words say what it is. -->
  <key>NSLocalNetworkUsageDescription</key>
  <string>Some websites, like X and video calls, open live connections that can reach devices on your network.</string>
  <key>NSBluetoothAlwaysUsageDescription</key>
  <string>Websites you visit can ask to connect to a Bluetooth device. Arc asks you first, for each site.</string>
  <key>NSLocationUsageDescription</key>
  <string>Websites you visit can ask where you are. Arc asks you first, for each site.</string>
  <key>NSLocationWhenInUseUsageDescription</key>
  <string>Websites you visit can ask where you are. Arc asks you first, for each site.</string>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>To show and join your next meeting, and add an event when you choose Add to calendar. Nothing leaves this Mac.</string>
  <key>NSCalendarsUsageDescription</key>
  <string>To show and join your next meeting, and add an event when you choose Add to calendar. Nothing leaves this Mac.</string>
  <key>NSContactsUsageDescription</key>
  <string>To fill in your own address from your card in Contacts, when you ask. Arc reads only your card, and nothing leaves this Mac.</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Files you download are saved to your Downloads folder, and an agent you ask can read files there.</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>An agent you ask can read and change files in your Documents folder.</string>
  <key>NSDesktopFolderUsageDescription</key>
  <string>An agent you ask can read and change files on your Desktop.</string>
  <key>NSRemovableVolumesUsageDescription</key>
  <string>An agent you ask can read and change files on this disk.</string>
  <key>NSNetworkVolumesUsageDescription</key>
  <string>An agent you ask can read and change files on this network disk.</string>
  ${GOOGLE_KEYS}
</dict>
</plist>
PLIST

# SwiftPM builds the executable, but doesn't run Xcode's App Intents metadata
# extraction phase. Compile the small declarations file once for its constant
# values, then let Apple's processor put the actions into the app bundle.
# The temporary definitions satisfy references to the browser without building
# the entire UI a second time; the real executable was compiled above.
INTENTS="$SCRATCH/app-intents"
mkdir -p "$INTENTS"
cat > "$INTENTS/bridge.swift" <<'SWIFT'
import Foundation
struct Bookmark { static func keepable(_ url: URL) -> Bool { true } }
enum Links {
    static func take(_ url: URL) {}
    @MainActor static func requestNewTab() {}
}
SWIFT
printf '%s\n' '["AppIntent","AppEntity"]' > "$INTENTS/protocols.json"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TRIPLE="$(uname -m)-apple-macosx$MINIMUM"
# One spelling of the source for the compiler's constant values and the
# processor's list, which matches them by path: in a tree reached through a
# symlink (the farm's rev trees, /Users/Shared/arc-lanes) $PWD and the
# compiler's own working directory differ, and every action was refused
# ("Unable to find matching source file").
INTENT_SOURCE="$(pwd -P)/Sources/Fast/SystemIntents.swift"
xcrun swiftc -parse-as-library -whole-module-optimization -c \
  -module-name Fast -target "$TRIPLE" -sdk "$SDK" \
  -Xfrontend -const-gather-protocols-file -Xfrontend "$INTENTS/protocols.json" \
  -emit-const-values-path "$INTENTS/Fast.swiftconstvalues" \
  "$INTENT_SOURCE" "$INTENTS/bridge.swift" -o "$INTENTS/Fast.o"
printf '%s\n' "$INTENT_SOURCE" > "$INTENTS/sources.list"
printf '%s\n' "$PWD/$INTENTS/Fast.swiftconstvalues" > "$INTENTS/const.list"
xcrun appintentsmetadataprocessor --output "$PWD/$APP/Contents/Resources" \
  --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
  --module-name Fast --sdk-root "$SDK" \
  --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
  --platform-family macOS --deployment-target "$MINIMUM" --target-triple "$TRIPLE" \
  --source-file-list "$PWD/$INTENTS/sources.list" \
  --swift-const-vals-list "$PWD/$INTENTS/const.list" --force
test -s "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata"
if [ -n "$APP_KEY" ] && [ "$(python3 scripts/runs/build_cache.py app-key "$CONFIG" "$ARCH_KEY" 2>/dev/null || true)" = "$APP_KEY" ]; then
  python3 scripts/runs/build_cache.py app-store "$APP_KEY" "$APP" || echo "app cache: not saved" >&2
fi
fi # ARC_APP_HIT

# Where this build looks for newer ones. Left out when there is nowhere to
# look, and then the app never checks: see Updater.feed.
# arc Dev is never updated: it is whatever was last built here.
if [ -n "${ARC_DOWNLOAD_URL:-}" ] && [ "$STEP" != "app" ]; then
  /usr/libexec/PlistBuddy -c "Add :ArcFeed string ${ARC_DOWNLOAD_URL%/}/appcast.json" "$APP/Contents/Info.plist"
fi

# Task release artifacts carry the job name before their final signature.
if [ -n "${ARC_TASK_NAME:-}" ]; then
  python3 - "$APP/Contents/Info.plist" "$ARC_TASK_NAME" <<'PYNAME'
import pathlib, plistlib, sys
path = pathlib.Path(sys.argv[1])
info = plistlib.loads(path.read_bytes())
info['CFBundleName'] = info['CFBundleDisplayName'] = sys.argv[2]
path.write_bytes(plistlib.dumps(info, sort_keys=False))
PYNAME
fi

if [ "$STEP" = app ] && [ "${ARC_LAUNCH_PREVIEW:-}" = 1 ]; then
  /usr/libexec/PlistBuddy -c "Add :ArcLaunchArrivalPreview bool true" "$APP/Contents/Info.plist"
fi

# A debug build (docs/debug-builds.md): ARC_DEBUG names what its journal
# writes down (DebugLog), "pip" for the floating window, and turns on the
# freeze watch.
if [ -n "${ARC_DEBUG:-}" ]; then
  /usr/libexec/PlistBuddy -c "Delete :ArcDebug" "$APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :ArcDebug string $ARC_DEBUG" "$APP/Contents/Info.plist"
fi

# Signing. A Developer ID certificate, when there is one, with the hardened
# runtime Gatekeeper insists on for anything notarised; otherwise ad-hoc,
# which is enough for the app to run on the machine that built it, and
# which the updater refuses to swap anything in under.
# Arc's own team first: adhd's keychain also holds another company's
# Developer ID, listed before ours, and builds there were signed with it.
DEVELOPER_IDS="$(security find-identity -v -p codesigning ${IDENTITY_KEYCHAIN_ARGS[@]+"${IDENTITY_KEYCHAIN_ARGS[@]}"} 2>/dev/null \
  | grep -oE '"(Developer ID Application|Apple Development): [^"]*"' | tr -d '"' || true)"
IDENTITY="${ARC_SIGN_IDENTITY:-$( { grep -F '(25UG4QYN9F)' <<<"$DEVELOPER_IDS" || head -1 <<<"$DEVELOPER_IDS"; } | head -1 || true)}"
# ARC_SIGN_IDENTITY=- signs ad hoc even where a Developer ID is in the
# keychain: a contributor's own certificate is not needed for a dev build.
[ "$IDENTITY" != - ] || IDENTITY=""
# Some entitlements only work with a Developer ID provisioning profile that
# carries them: passkeys (Apple grants browsers it on request) and site
# notifications that show the sender's face (Communication Notifications,
# SiteNotices). A restricted entitlement with no profile behind it is an app
# that won't open, so each goes in only when the profile says so, and the
# profile only into the app whose id it was made for: arc, never arc Dev.
ENTITLEMENTS="arc.entitlements"
PROFILE="${ARC_PROVISION_PROFILE:-arc.provisionprofile}"
if [ -f "$PROFILE" ]; then
  if python3 - "$PROFILE" arc.entitlements build/entitlements.plist "$BUNDLE_ID" <<'PYPROFILE'
import plistlib, sys
# The profile's plist lies in its signed envelope as it is: read straight
# out, with no keychain (security cms needs one, which SSH and launchd
# jobs may not have).
raw = open(sys.argv[1], 'rb').read()
start, end = raw.find(b'<?xml'), raw.find(b'</plist>')
if start < 0 or end < 0:
    print('profile: unreadable; signed without it')
    sys.exit(1)
profile = plistlib.loads(raw[start:end + len(b'</plist>')])
granted = profile.get('Entitlements', {})
app_id = granted.get('com.apple.application-identifier', '')
if app_id.split('.', 1)[-1] != sys.argv[4]:
    print(f"profile: made for {app_id}, not {sys.argv[4]}; signed without it")
    sys.exit(1)
entitlements = plistlib.loads(open(sys.argv[2], 'rb').read())
# How macOS ties the app to the profile: without these the rest is refused.
for key in ('com.apple.application-identifier', 'com.apple.developer.team-identifier'):
    entitlements[key] = granted[key]
carried = [key for key in ('com.apple.developer.web-browser.public-key-credential',
                           'com.apple.developer.usernotifications.communication',
                           'com.apple.developer.usernotifications.time-sensitive') if granted.get(key) is True]
for key in carried:
    entitlements[key] = True
open(sys.argv[3], 'wb').write(plistlib.dumps(entitlements))
print('profile: ' + (', '.join(key.rsplit('.', 1)[-1] for key in carried) or 'nothing restricted'))
PYPROFILE
  then
    cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
    ENTITLEMENTS="build/entitlements.plist"
  fi
fi
if [ -n "$IDENTITY" ] && ! unlock_found_keychain; then
  IDENTITY=""
fi
if [ "${ARC_CEF:-0}" = 1 ]; then
  case "$ARCH_KEY" in arm64|universal) ;; *) echo 'ARC_CEF=1 requires an arm64 slice' >&2; exit 1 ;; esac
  CEF_DIR="${ARC_CEF_DIR:-$(bash scripts/cef/fetch.sh)}"
  CEF_HELPER="${ARC_CEF_HELPER:-}"
  if [ -z "$CEF_HELPER" ]; then
    [ "$STEP" = app ] || { echo 'CEF: production assembly requires the real ARC_CEF_HELPER' >&2; exit 1; }
    CEF_HELPER="build/cef-helper-stub"
    xcrun clang -arch arm64 -mmacosx-version-min="$MINIMUM" -O2 \
      scripts/cef/helper-stub.c -o "$CEF_HELPER"
    echo 'CEF: using packaging stub; set ARC_CEF_HELPER for the real ArcCore host'
  fi
  if [ "$STEP" != app ]; then
    case "$IDENTITY" in ''|-) echo 'CEF: production assembly requires Developer ID signing' >&2; exit 1 ;; esac
    [ "$(basename "$CEF_HELPER")" = ArcCore ] || { echo 'CEF: production helper must be ArcCore, not a packaging stub' >&2; exit 1; }
  fi
  ARC_SIGN_KEYCHAIN="${ARC_SIGN_KEYCHAIN:-}" bash scripts/cef/embed.sh \
    "$APP" "$CEF_DIR" "$CEF_HELPER" "${IDENTITY:--}" "$ENTITLEMENTS"
elif [ -n "$IDENTITY" ]; then
  codesign --force --deep --timestamp --options runtime \
    --entitlements "$ENTITLEMENTS" \
    ${SIGN_KEYCHAIN_ARGS[@]+"${SIGN_KEYCHAIN_ARGS[@]}"} --sign "$IDENTITY" "$APP"
  codesign --force --timestamp --options runtime \
    --entitlements "$ENTITLEMENTS" \
    ${SIGN_KEYCHAIN_ARGS[@]+"${SIGN_KEYCHAIN_ARGS[@]}"} --sign "$IDENTITY" "$APP"
  echo "signed as: $IDENTITY"
else
  codesign --force --deep --sign - "$APP"
  codesign --force --sign - "$APP"
  [ "$STEP" != "app" ] && echo "no Developer ID certificate found, the DMG will only open on this Mac" >&2
fi
codesign --verify --deep --strict "$APP"

case "$STEP" in prod|dmg|ship) python3 scripts/release/sdk_guard.py "$APP" ;; esac

echo "built: $APP ($VERSION, build $BUILD)"
# The fork lives in /Applications as Arc.app: each build replaces that copy.
if [ "$STEP" = "app" ]; then
  rm -rf "/Applications/$DISPLAY_NAME.app"
  ditto "$APP" "/Applications/$DISPLAY_NAME.app"
  echo "installed: /Applications/$DISPLAY_NAME.app"
fi
case "$STEP" in app|prod) exit 0 ;; esac

# Shipping, the app is notarised before anything is packed: Apple looks it
# over, and the ticket is stapled to the bundle itself. Then the copy inside
# the disk image can say it is notarised on a Mac that is offline, which is
# what lets Open arc take the quarantine flag off it, so macOS asks once, not
# twice, and the ZIP the updater fetches carries the same stapled app.
[ "$STEP" = "ship" ] && [ -z "$IDENTITY" ] && { echo "can't ship without a Developer ID certificate" >&2; exit 1; }
ZIP="build/$NAME.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
# Apple's ticket can lag behind "Accepted" by a minute or two.
staple() {
  local tries=0
  until xcrun stapler staple "$1"; do
    tries=$((tries + 1))
    [ "$tries" -lt 6 ] || return 1
    sleep 20
  done
}

if [ "$STEP" = "ship" ]; then
  unlock_release_keychain
  xcrun notarytool submit "$ZIP" --keychain-profile "${ARC_NOTARY_PROFILE:-arc}" ${NOTARY_KEYCHAIN_ARGS[@]+"${NOTARY_KEYCHAIN_ARGS[@]}"} --wait
  # Each embedded helper carries its own offline ticket. The
  # accepted parent submission covers these signatures; this submits no code.
  python3 scripts/security/staple_nested.py "$APP"
  staple "$APP"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
fi
# The ZIP is what the updater fetches, and its hash is what the updater
# checks before opening it.
SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
echo "packed: $ZIP"
# An arm64-only release half is the ZIP alone: the public disk image stays the
# universal one, and the site's row comes from its half API (worker.sh).
if [ "${ARC_ZIP_ONLY:-}" = 1 ]; then
  echo "shipped: $ZIP only (ARC_ZIP_ONLY: no disk image, no appcast)"
  exit 0
fi

# Open arc: the one thing in the disk image, see Installer/Open/main.swift.
# A small app of its own, built for both kinds of Mac and for older macOS
# than arc's, so that on a Mac arc can't run on it can say why. arc.app
# goes inside it whole, signature and staple untouched: the launcher is
# signed around it, not through it.
LAUNCHER="build/installer/Open arc.app"
rm -rf build/installer
mkdir -p "$LAUNCHER/Contents/MacOS" "$LAUNCHER/Contents/Resources/Payload"
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target "$ARCH-apple-macos12" Installer/Open/*.swift \
    -o "build/installer/open-$ARCH" 2>/dev/null
done
lipo -create build/installer/open-arm64 build/installer/open-x86_64 -output "$LAUNCHER/Contents/MacOS/Open arc"
rm -f build/installer/open-*
strip -x "$LAUNCHER/Contents/MacOS/Open arc"
ditto "$APP" "$LAUNCHER/Contents/Resources/Payload/$NAME.app"
# The disk image's window is dark whatever the Mac's look: the dark icon.
cp Icon/Arc/Arc-dark.icns "$LAUNCHER/Contents/Resources/arc.icns"
# Which image this launcher came in, so it puts away that one and no other.
STAMP="$BUILD-$(uuidgen)"
cat > "$LAUNCHER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Open Arc</string>
  <key>CFBundleDisplayName</key><string>Open Arc</string>
  <key>CFBundleExecutable</key><string>Open arc</string>
  <key>CFBundleIdentifier</key><string>dev.serafim.fast.installer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>arc</string>
  <key>CFBundleIconName</key><string>arc</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <!-- No Dock icon for the half second it usually runs; it takes one when
       it has a window to show. -->
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>ArcImageStamp</key><string>$STAMP</string>
</dict>
</plist>
PLIST
if [ -n "$IDENTITY" ]; then
  unlock_release_keychain
  codesign --force --timestamp --options runtime ${SIGN_KEYCHAIN_ARGS[@]+"${SIGN_KEYCHAIN_ARGS[@]}"} --sign "$IDENTITY" "$LAUNCHER"
else
  codesign --force --sign - "$LAUNCHER" 2>/dev/null || true
fi
codesign --verify --deep --strict "$LAUNCHER"

# The disk image: Open arc alone, on the welcome's dark ground and light,
# drawn by Installer/background.swift and laid out by Installer/dmg.py
# through dmgbuild, which writes the Finder's layout file itself, so no
# Finder is scripted and no window opens mid-build. dmgbuild is installed
# into .build the first time, and needs Python 3 and a network then;
# without it the image is a plain one with Open arc in it.
DMG="build/$NAME.dmg"
ART="build/installer/art"
rm -f "$DMG"
DMGBUILD=".build/dmgbuild/bin/dmgbuild"
# A venv made where the repository used to be points at a python that is no
# longer there: made again, rather than trusted because the file exists.
if [ ! -x "$DMGBUILD" ] || ! "$DMGBUILD" --help >/dev/null 2>&1; then
  rm -rf .build/dmgbuild
  { python3 -m venv .build/dmgbuild && .build/dmgbuild/bin/pip install --quiet "dmgbuild==1.6.7"; } >/dev/null 2>&1 || true
fi
if [ -x "$DMGBUILD" ] \
  && swift Installer/background.swift "$ART" >/dev/null \
  && tiffutil -cathidpicheck "$ART/background.png" "$ART/background@2x.png" -out "$ART/background.tiff" >/dev/null 2>&1
then
  "$DMGBUILD" -s Installer/dmg.py \
    -D launcher="$LAUNCHER" -D background="$ART/background.tiff" -D icon="$DARK/arc.icns" \
    "$NAME" "$DMG" >/dev/null
else
  echo "note: no dmgbuild, a plain disk image, without its window laid out" >&2
  hdiutil create -volname "$NAME" -srcfolder "$LAUNCHER" -ov -format UDZO -quiet "$DMG"
fi
rm -rf build/installer
if [ -n "$IDENTITY" ]; then
  unlock_release_keychain
  codesign --force --timestamp ${SIGN_KEYCHAIN_ARGS[@]+"${SIGN_KEYCHAIN_ARGS[@]}"} --sign "$IDENTITY" "$DMG"
fi
echo "packed: $DMG"

# What the updater reads. The newest release's notes, NOTES.md up to its
# first ---, as a JSON string.
if [ -z "${ARC_DOWNLOAD_URL:-}" ]; then
  echo "no appcast: ARC_DOWNLOAD_URL isn't set, so this build doesn't update itself"
else
BASE="${ARC_DOWNLOAD_URL%/}"
NOTES='""'
if [ -f NOTES.md ]; then
  NOTES="$(awk '/^---[[:space:]]*$/ { exit } { print }' NOTES.md | python3 -c 'import json, sys; print(json.dumps(sys.stdin.read().strip()))')"
fi
cat > build/appcast.json <<JSON
{
  "version": "$VERSION",
  "build": $BUILD,
  "url": "$BASE/$NAME.zip",
  "dmg": "$BASE/$NAME.dmg",
  "sha256": "$SHA",
  "notes": $NOTES,
  "changelog": "${ARC_CHANGELOG_URL:-$BASE/changelog/$VERSION}",
  "minimumSystemVersion": "$MINIMUM"
}
JSON
echo "wrote: build/appcast.json ($VERSION, build $BUILD)"
fi
[ "$STEP" = "dmg" ] && exit 0

# The image is notarised too, and its ticket stapled, so it opens on a Mac
# that has never seen this app and is offline.
unlock_release_keychain
xcrun notarytool submit "$DMG" --keychain-profile "${ARC_NOTARY_PROFILE:-arc}" ${NOTARY_KEYCHAIN_ARGS[@]+"${NOTARY_KEYCHAIN_ARGS[@]}"} --wait
staple "$DMG"
echo "shipped: $DMG and $ZIP, ./release.sh is what puts a build on the site"
