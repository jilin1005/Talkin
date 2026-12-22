#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ${SIGN_IDENTITY:-} != 'Developer ID Application: '* ]] || ! security find-identity -v -p codesigning | grep -F "\"$SIGN_IDENTITY\"" >/dev/null; then
  echo 'Set SIGN_IDENTITY to the full name of an installed Developer ID Application identity.' >&2
  exit 1
fi
: ${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool Keychain profile name.}
zsh scripts/build-app.sh
app=dist/Talkin.app
version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
archive="Talkin-$version-macOS.zip"
work=$(mktemp -d dist/.notarize.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
ditto -c -k --keepParent "$app" "$work/submission.zip"
xcrun notarytool submit "$work/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$work/result.plist"
plutil -p "$work/result.plist"
[[ $(plutil -extract status raw -o - "$work/result.plist") == Accepted ]] || exit 1
xcrun stapler staple "$app"
ditto -c -k --keepParent "$app" "$work/$archive"
ditto -x -k "$work/$archive" "$work/unpacked"
verified="$work/unpacked/Talkin.app"
codesign --verify --strict --verbose=2 "$verified"
xcrun stapler validate "$verified"
syspolicy_check distribution "$verified"
spctl --assess --type execute --verbose=2 "$verified"
mv "$work/$archive" dist/
cd dist
shasum -a 256 "$archive" | tee "$archive.sha256"
