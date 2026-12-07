#!/bin/bash
# Build Meemo and assemble it into a runnable .app bundle (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
BUILD_DIR=".build/$CONFIG"
APP="Meemo.app"

swift build -c "$CONFIG"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BUILD_DIR/Meemo" "$APP/Contents/MacOS/Meemo"
# Sparkle: embed the framework (ditto keeps the Versions/ symlinks) and let
# the executable find it. Meemo isn't sandboxed, so Sparkle's XPC services
# are unnecessary (per Sparkle's sandboxing guide) and are dropped.
ditto "$BUILD_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/XPCServices" \
       "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Meemo"
cp -R "$BUILD_DIR/Meemo_MeemoCore.bundle" "$APP/Contents/Resources/"
# Icon Composer document -> Assets.car + Meemo.icns, exactly like Xcode does.
# A raw .icon file in Resources is NOT read by the runtime; actool must compile it.
if [ -d "Meemo.icon" ]; then
    ICON_BUILD=".build/icon-compile"
    rm -rf "$ICON_BUILD"
    mkdir -p "$ICON_BUILD"
    xcrun actool Meemo.icon --compile "$ICON_BUILD" \
        --output-format human-readable-text --notices --warnings \
        --output-partial-info-plist "$ICON_BUILD/partial.plist" \
        --app-icon Meemo --include-all-app-icons \
        --enable-on-demand-resources NO --development-region en \
        --target-device mac --minimum-deployment-target 26.0 --platform macosx
    cp "$ICON_BUILD/Assets.car" "$APP/Contents/Resources/Assets.car"
    cp "$ICON_BUILD/Meemo.icns" "$APP/Contents/Resources/Meemo.icns"
fi
cp scripts/Info.plist "$APP/Contents/Info.plist"

# Sign with a real identity when available so the Accessibility (TCC) grant
# survives rebuilds; fall back to ad-hoc. Notarization-ready builds always use
# the Developer ID identity with Hardened Runtime and a secure timestamp.
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 'Developer ID Application' | sed -E 's/^ *[0-9]+\) [0-9A-F]+ \"(.*)\"$/\1/')"
if [ -n "$IDENTITY" ]; then
    SIGN=(codesign --force --options runtime --timestamp --sign "$IDENTITY")
else
    SIGN=(codesign --force --sign -)
fi
# Inside-out: Sparkle's helpers, the framework, then the app. Re-signing
# Sparkle under our Team ID keeps hardened-runtime library validation happy.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
"${SIGN[@]}" "$SPARKLE/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Updater.app"
"${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$APP"
if [ -n "$IDENTITY" ]; then
    echo "signed with: $IDENTITY (hardened runtime)"
else
    echo "signed ad-hoc (NOT notarizable)"
fi
echo "built $APP"
echo "run with: open $APP"
