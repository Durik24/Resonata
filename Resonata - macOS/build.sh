#!/bin/bash
# Builds Resonata.app without needing an Xcode project.
#   ./build.sh          build (into this folder)
#   ./build.sh run      build, install into /Applications, launch from there
set -euo pipefail

cd "$(dirname "$0")"
APP="Resonata.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

# Every Swift file in the project root is app source (tests live in Tests/),
# so new files are picked up without editing this list.
swiftc -O -target "$(uname -m)-apple-macos14.0" \
    -o "$APP/Contents/MacOS/Resonata" \
    *.swift

# MediaRemote adapter (Vendor/mediaremote-adapter): a small Objective-C
# framework that /usr/bin/perl loads to read now-playing for every player.
# Built here with clang so no CMake is needed. Bundled, never linked.
ADAPTER=Vendor/mediaremote-adapter
FW="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$FW/Versions/A/Resources" "$FW/Versions/A/Headers" "$APP/Contents/Resources"
clang -dynamiclib -fobjc-arc -fvisibility=default -arch "$(uname -m)" -mmacosx-version-min=14.0 \
    -I"$ADAPTER/include" -I"$ADAPTER/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    -o "$FW/Versions/A/MediaRemoteAdapter" \
    "$ADAPTER"/src/adapter/*.m "$ADAPTER"/src/private/*.m "$ADAPTER"/src/utility/*.m
cp "$ADAPTER/include/MediaRemoteAdapter.h" "$FW/Versions/A/Headers/"
# Its BSD 3-Clause license asks for the notice to travel with the binary.
cp "$ADAPTER/LICENSE" "$FW/Versions/A/Resources/LICENSE"
cat > "$FW/Versions/A/Resources/Info.plist" <<'FWPLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key>         <string>com.vandenbe.MediaRemoteAdapter</string>
    <key>CFBundleName</key>               <string>MediaRemoteAdapter</string>
    <key>CFBundleExecutable</key>         <string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key>        <string>FMWK</string>
    <key>CFBundleShortVersionString</key> <string>0.1</string>
    <key>CFBundleVersion</key>            <string>0.1.0</string>
</dict></plist>
FWPLIST
( cd "$FW" && ln -sfn A Versions/Current && ln -sfn Versions/Current/MediaRemoteAdapter MediaRemoteAdapter \
  && ln -sfn Versions/Current/Resources Resources && ln -sfn Versions/Current/Headers Headers )
cp "$ADAPTER/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/"

# The icon, drawn by Icon/make-icon.swift (run it again after changing it).
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>Resonata</string>
    <key>CFBundleExecutable</key>        <string>Resonata</string>
    <key>CFBundleIdentifier</key>        <string>com.local.resonata</string>
    <key>CFBundleVersion</key>           <string>21</string>
    <key>CFBundleShortVersionString</key><string>1.0.20</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleIconFile</key>          <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>    <string>14.0</string>
    <!-- No Dock icon, no app switcher entry — it lives in the notch. -->
    <key>LSUIElement</key>               <true/>
    <!-- The bundle has no .lproj folders, so macOS took it for English-only
         and gave it English names for everything it names itself: "Notes"
         and "Calendar" on the apps page of a Czech Mac, where Finder and the
         Dock say "Poznámky" and "Kalendář". -->
    <key>CFBundleAllowMixedLocalizations</key> <true/>
    <!-- Never App Nap: a napped agent draws a click's result seconds late. -->
    <key>NSAppSleepDisabled</key>          <true/>
    <!-- resonata://show?title=… lets scripts put a message in the notch. -->
    <key>CFBundleURLTypes</key>
    <array><dict>
        <key>CFBundleURLName</key>      <string>com.local.resonata.post</string>
        <key>CFBundleURLSchemes</key>   <array><string>resonata</string></array>
    </dict></array>
    <!-- No audio-capture key: Resonata never listens to the computer's sound. -->
    <!-- Required, or the AppleScript calls to Spotify/Music are killed on sight. -->
    <key>NSAppleEventsUsageDescription</key>
    <string>Resonata reads what you are currently playing.</string>
    <!-- Asked only when "Focus on and off" is switched on in Settings. -->
    <key>NSFocusStatusUsageDescription</key>
    <string>Resonata řekne v notchi, když se zapne nebo vypne režim soustředění.</string>
    <!-- Asked only when you click "Připojit kalendář"; read-only. -->
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Resonata ukazuje v notchi tvoje dnešní události.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Resonata ukazuje v notchi tvoje dnešní události.</string>
</dict>
</plist>
PLIST

# Sign with the stable "Resonata Dev" identity if setup-signing.sh has created
# it, otherwise ad-hoc.
#
# The difference matters more than it looks. An ad-hoc signature is a hash of
# the binary, so every rebuild is a brand-new identity to macOS — and
# permissions are tied to identity. With ad-hoc signing, every build silently
# revoked Automation and the app looked broken until it was granted again.
# Without *any* signature, macOS refuses to grant it at
# all.
IDENTITY="Resonata Dev"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    codesign --force --deep --sign "$IDENTITY" "$APP"
else
    codesign --force --deep --sign - "$APP"
    echo "note: signed ad-hoc — permissions reset on every build."
    echo "      Run ./setup-signing.sh once to fix that."
fi

echo "Built $PWD/$APP"

# The copy that runs day to day — and starts at login — lives in
# /Applications, not in this folder: moving or tidying the project must not
# quietly stop Resonata starting. The first launch from there moves the login
# item over (see `openAtLoginOnce`).
if [ "${1:-}" = "run" ]; then
    pkill -x Resonata 2>/dev/null || true
    sleep 0.5
    rm -rf "/Applications/$APP"
    ditto "$APP" "/Applications/$APP"
    # Finder caches icons by modification date; nudge it to look again.
    touch "/Applications/$APP"
    open "/Applications/$APP"
    echo "Installed to /Applications/$APP and launched. Quit it later with: pkill -x Resonata"
fi
