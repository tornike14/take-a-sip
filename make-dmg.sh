#!/bin/bash
# Builds site/download/TakeASip.dmg: a window with the app, an Applications shortcut and an arrow
# between them, like most Mac apps. Run ./build.sh first. Finder lays out the window, so the first
# run asks once for permission to control Finder.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Take a Sip.app"
VOL="Take a Sip"
STAGE=build/dmg-stage
RW=build/TakeASip-rw.dmg
OUT=site/download/TakeASip.dmg

[ -d "$APP" ] || { echo "Run ./build.sh first"; exit 1; }

# Notarize when the app is signed with a Developer ID and the "takeasip" notary profile exists
# (xcrun notarytool store-credentials takeasip ...). Then Gatekeeper opens it without a warning.
PROFILE=takeasip
SIGN_ID=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)$/\1/p' | head -1)
NOTARIZE=0
if [ -n "$SIGN_ID" ] && xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then NOTARIZE=1; fi
[ "$NOTARIZE" = 1 ] || echo "Not notarizing: needs a Developer ID signature and the '$PROFILE' notary profile"

notarize() {   # $1 = file to submit; waits for Apple's answer, prints the log if it's rejected
  local out id
  out=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1) || true
  echo "$out" | grep -E "id:|status:" | tail -2
  if ! echo "$out" | grep -q "status: Accepted"; then
    id=$(echo "$out" | sed -n 's/^ *id: //p' | head -1)
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$PROFILE"
    echo "Notarization failed for $1"; exit 1
  fi
}

if [ "$NOTARIZE" = 1 ]; then
  echo "Notarizing the app..."
  rm -f build/notarize.zip
  ditto -c -k --keepParent "$APP" build/notarize.zip
  notarize build/notarize.zip
  xcrun stapler staple -q "$APP"
  rm -f build/notarize.zip
fi
[ -f dmg/background@2x.png ] || "$APP/Contents/MacOS/Sip" --dmg-art dmg

# Unmount a leftover copy from an earlier run.
[ -d "/Volumes/$VOL" ] && hdiutil detach "/Volumes/$VOL" -force -quiet || true

rm -rf "$STAGE" "$RW"
mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
tiffutil -cathidpicheck dmg/background.png dmg/background@2x.png -out "$STAGE/.background/background.tiff" 2>/dev/null
cp "$APP/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"

hdiutil create -quiet -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$RW"
xcrun SetFile -a C "/Volumes/$VOL" 2>/dev/null || true   # use the custom volume icon

osascript <<OSA
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Take a Sip.app" of container window to {170, 200}
    set position of item "Applications" of container window to {490, 200}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA

# Copy the disk icon in after Finder is done (Finder can drop it), and leave out Spotlight's scratch folder.
cp "$APP/Contents/Resources/AppIcon.icns" "/Volumes/$VOL/.VolumeIcon.icns"
xcrun SetFile -a C "/Volumes/$VOL" 2>/dev/null || true
rm -rf "/Volumes/$VOL/.fseventsd"
sync
hdiutil detach -quiet "/Volumes/$VOL"
mkdir -p site/download
rm -f "$OUT"
hdiutil convert -quiet "$RW" -format ULMO -o "$OUT"   # LZMA, opens on macOS 10.15+
rm -f "$RW"

if [ "$NOTARIZE" = 1 ]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$OUT"
  echo "Notarizing the disk image..."
  notarize "$OUT"
  xcrun stapler staple -q "$OUT"
  spctl --assess --type open --context context:primary-signature -v "$OUT" 2>&1 | tail -1
fi
echo "Built $OUT ($(du -h "$OUT" | cut -f1))"
