#!/bin/bash
# Builds build/Nursi.dmg.
#   SIGN_IDENTITY   "Developer ID Application: ..." (optional; without it macOS warns people on first open)
#   NOTARY_PROFILE  notarytool keychain profile (required with SIGN_IDENTITY)
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/Build/Products/Release/Nursi.app"

xcodebuild -project Nursi.xcodeproj -scheme Nursi -derivedDataPath build -quiet test
xcodebuild -project Nursi.xcodeproj -scheme Nursi -configuration Release -derivedDataPath build -quiet \
  -destination 'generic/platform=macOS' build

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE together with SIGN_IDENTITY}"
  codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" "${app}/Contents/Helpers/nursi"
  codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
    --entitlements Config/Nursi.entitlements "${app}"
else
  echo "Not signed with a Developer ID: macOS will warn people on first open." >&2
fi
codesign --verify --deep --strict "${app}"

stage="$(mktemp -d)"
trap 'rm -rf "${stage}"' EXIT
cp -R "${app}" "${stage}/"
ln -s /Applications "${stage}/Applications"
hdiutil create -volname Nursi -srcfolder "${stage}" -format ULFO -ov -quiet build/Nursi.dmg

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --timestamp --sign "${SIGN_IDENTITY}" build/Nursi.dmg
  xcrun notarytool submit build/Nursi.dmg --keychain-profile "${NOTARY_PROFILE}" --wait
  xcrun stapler staple build/Nursi.dmg
fi
ls -lh build/Nursi.dmg
