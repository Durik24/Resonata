#!/bin/bash
# Xcode build phase: puts into the built app what build.sh puts into
# Resonata.app besides the compiled Swift — the MediaRemote adapter framework,
# its perl loader, and the icon. Keep in step with build.sh.
set -euo pipefail
cd "$SRCROOT"

APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
ADAPTER=Vendor/mediaremote-adapter
FW="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"

rm -rf "$FW"
mkdir -p "$FW/Versions/A/Resources" "$FW/Versions/A/Headers" "$APP/Contents/Resources"
clang -dynamiclib -fobjc-arc -fvisibility=default -arch "$(uname -m)" -mmacosx-version-min=14.0 \
    -I"$ADAPTER/include" -I"$ADAPTER/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    -o "$FW/Versions/A/MediaRemoteAdapter" \
    "$ADAPTER"/src/adapter/*.m "$ADAPTER"/src/private/*.m "$ADAPTER"/src/utility/*.m
cp "$ADAPTER/include/MediaRemoteAdapter.h" "$FW/Versions/A/Headers/"
cp "$ADAPTER/LICENSE" "$FW/Versions/A/Resources/LICENSE"
# Same framework Info.plist as build.sh writes.
awk '/^cat > "\$FW\/Versions\/A\/Resources\/Info.plist" <<.FWPLIST.$/{f=1;next} /^FWPLIST$/{f=0} f' \
    build.sh > "$FW/Versions/A/Resources/Info.plist"
( cd "$FW" && ln -sfn A Versions/Current && ln -sfn Versions/Current/MediaRemoteAdapter MediaRemoteAdapter \
  && ln -sfn Versions/Current/Resources Resources && ln -sfn Versions/Current/Headers Headers )
cp "$ADAPTER/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Xcode signs the app after this phase, but not code it didn't build itself,
# and an unsigned framework inside makes the app's signature invalid.
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$FW"
