#!/bin/bash
# Builds "Take a Sip.app" (Apple silicon + Intel) into build/.
#   --install   copy it to /Applications and open it
#   --dmg       also make site/download/TakeASip.dmg for the landing page (make-dmg.sh)
#   --icon      redraw the icon art from the bottle code first (icon/art, icon/AppIcon.icon)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --arch arm64 --arch x86_64
APP="build/Take a Sip.app"
rm -rf build/*.app
mkdir -p "$APP/Contents/MacOS"
cp .build/apple/Products/Release/Sip "$APP/Contents/MacOS/Sip"
cp Info.plist "$APP/Contents/Info.plist"
if [[ " $* " == *" --icon "* ]]; then
  "$APP/Contents/MacOS/Sip" --icon-art icon/art
  cp icon/art/bottle.png icon/AppIcon.icon/Assets/bottle.png
  sips -Z 256 icon/art/icon-flat.png --out site/icon-256.png > /dev/null
  sips -Z 64 icon/art/icon-flat.png --out site/icon-64.png > /dev/null
  sips --cropToHeightWidth 830 830 icon/art/icon-flat.png --out build/icon-square.png > /dev/null
  sips -Z 64 build/icon-square.png --out site/favicon.png > /dev/null
  sips -Z 180 -s format png icon/art/icon-touch.png --out site/apple-touch-icon.png > /dev/null
  sips -Z 512 icon/art/icon-flat.png --out site/icon-512.png > /dev/null
fi
# The icon: Liquid Glass layers (Assets.car) for macOS 26+, plus a flat AppIcon.icns for older macOS.
mkdir -p "$APP/Contents/Resources"
xcrun actool "$PWD/icon/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --app-icon AppIcon \
  --enable-on-demand-resources NO --development-region en --target-device mac --platform macosx \
  --minimum-deployment-target 14.0 --include-all-app-icons \
  --output-partial-info-plist "$PWD/build/icon-partial.plist" > /dev/null
# Developer ID + hardened runtime when the certificate is in the keychain (needed for notarization),
# otherwise an ad-hoc signature that only runs on this Mac without a warning.
SIGN_ID=$(security find-identity -v -p codesigning | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)
if [ -n "$SIGN_ID" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
  echo "Signed with $SIGN_ID"
else
  codesign --force --sign - "$APP"
  echo "No Developer ID certificate: ad-hoc signature (people will need Open Anyway)"
fi
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Sip"))"
for arg in "$@"; do
  case "$arg" in
    --dmg)
      ./make-dmg.sh
      ;;
    --install)
      pkill -x Sip || true
      rm -rf /Applications/Sip.app "/Applications/Take a Sip.app"
      cp -R "$APP" "/Applications/Take a Sip.app"
      open "/Applications/Take a Sip.app"
      echo "Installed /Applications/Take a Sip.app"
      ;;
  esac
done
