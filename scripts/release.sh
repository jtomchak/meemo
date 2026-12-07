#!/bin/bash
# Full distribution pipeline: notarization-ready build -> Apple notary ->
# staple -> DMG (also notarized + stapled) -> local Gatekeeper verification.
#
# Prerequisite (one-time, only Jesse can do this):
#   xcrun notarytool store-credentials meemo-notary \
#     --apple-id <apple-id> --password <app-specific-password> --team-id NSLC4354J7
# (app-specific password: appleid.apple.com -> Sign-In and Security)
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-meemo-notary}"
VERSION="$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)"
mkdir -p dist
rm -f "dist/Meemo-${VERSION}.dmg" "dist/Meemo-${VERSION}.zip"

echo "== building Meemo ${VERSION} =="
./scripts/build-app.sh release
codesign --verify --deep --strict Meemo.app
echo "codesign verified (including embedded Sparkle)"

echo "== submitting app for notarization (profile: ${PROFILE}) =="
ditto -c -k --keepParent Meemo.app "dist/Meemo-${VERSION}.zip"
xcrun notarytool submit "dist/Meemo-${VERSION}.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple Meemo.app
xcrun stapler validate Meemo.app
echo "app notarized and stapled"
rm -f "dist/Meemo-${VERSION}.zip"

echo "== building DMG =="
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R Meemo.app "$STAGE/Meemo.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Meemo" -srcfolder "$STAGE" -format UDZO -ov "dist/Meemo-${VERSION}.dmg" >/dev/null

echo "== submitting DMG for notarization =="
xcrun notarytool submit "dist/Meemo-${VERSION}.dmg" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "dist/Meemo-${VERSION}.dmg"

echo "== Gatekeeper verification =="
spctl --assess -vv -t execute Meemo.app
# spctl cannot usefully assess disk images directly ("no usable signature" /
# "Insufficient Context" on perfectly notarized+stapled DMGs). Verify the way
# an end user experiences it: mount the DMG and assess the app inside.
MOUNT="$(mktemp -d)"
if hdiutil attach "dist/Meemo-${VERSION}.dmg" -mountpoint "$MOUNT" -nobrowse >/dev/null 2>&1; then
    spctl --assess -vv -t execute "$MOUNT/Meemo.app"
    codesign --verify --strict "$MOUNT/Meemo.app"
    hdiutil detach "$MOUNT" >/dev/null 2>&1
else
    rm -rf "$MOUNT"
    echo "ERROR: DMG failed to mount" >&2
    exit 1
fi

# Sparkle appcast item: EdDSA-sign the final (stapled) DMG. The private key
# lives in the login keychain (generate_keys); set SPARKLE_KEY_FILE to sign
# from an exported key file instead (no keychain prompt).
echo "== Sparkle appcast item =="
BUILD="$(plutil -extract CFBundleVersion raw scripts/Info.plist)"
MIN_OS="$(plutil -extract LSMinimumSystemVersion raw scripts/Info.plist)"
SIGN_UPDATE=".build/artifacts/sparkle/Sparkle/bin/sign_update"
if [ -n "${SPARKLE_KEY_FILE:-}" ]; then
    ENCLOSURE="$("$SIGN_UPDATE" --ed-key-file "$SPARKLE_KEY_FILE" "dist/Meemo-${VERSION}.dmg")"
else
    ENCLOSURE="$("$SIGN_UPDATE" "dist/Meemo-${VERSION}.dmg")"
fi
cat > "dist/Meemo-${VERSION}.appcast-item.xml" <<ITEM
    <item>
      <title>Meemo ${VERSION}</title>
      <link>https://github.com/jtomchak/meemo/releases/tag/v${VERSION}</link>
      <sparkle:version>${BUILD}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MIN_OS}.0</sparkle:minimumSystemVersion>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <description><![CDATA[RELEASE_NOTES_HTML]]></description>
      <enclosure url="https://github.com/jtomchak/meemo/releases/download/v${VERSION}/Meemo-${VERSION}.dmg"
                 type="application/x-apple-diskimage"
                 ${ENCLOSURE} />
    </item>
ITEM
echo "appcast item: dist/Meemo-${VERSION}.appcast-item.xml (fill in RELEASE_NOTES_HTML, prepend to appcast.xml on gh-pages)"

echo "released: dist/Meemo-${VERSION}.dmg (Meemo ${VERSION})"
