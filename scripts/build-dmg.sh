#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

[[ $(uname -m) == arm64 ]] || { echo 'Build on Apple Silicon.' >&2; exit 1; }
if [[ -n ${NOTARY_PROFILE:-} ]]; then
  zsh scripts/notarize.sh
else
  zsh scripts/build-app.sh
fi

app=dist/Talkin.app
version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
archive="Talkin-$version-arm64.dmg"
work=$(mktemp -d dist/.dmg.XXXXXXXX)
stage="$work/stage"
volume="$PWD/$work/mounted"
cleanup() {
  if [[ -e "$volume/Talkin.app" ]]; then hdiutil detach "$volume" || return 1; fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$stage" "$volume"
ditto "$app" "$stage/Talkin.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Talkin $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$work/$archive"
if [[ -n ${NOTARY_PROFILE:-} ]]; then
  codesign --timestamp --sign "$SIGN_IDENTITY" "$work/$archive"
  xcrun notarytool submit "$work/$archive" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$work/result.plist"
  plutil -p "$work/result.plist"
  [[ $(plutil -extract status raw -o - "$work/result.plist") == Accepted ]]
  xcrun stapler staple "$work/$archive"
  xcrun stapler validate "$work/$archive"
fi
hdiutil verify "$work/$archive"
hdiutil attach -readonly -nobrowse -mountpoint "$volume" "$work/$archive"
[[ $(readlink "$volume/Applications") == /Applications ]]
codesign --verify --strict "$volume/Talkin.app"
[[ $("$volume/Talkin.app/Contents/MacOS/talkin" --version) == "$version" ]]
cmp Resources/AppIcon.icns "$volume/Talkin.app/Contents/Resources/AppIcon.icns"
hdiutil detach "$volume"
mv "$work/$archive" dist/
(cd dist && shasum -a 256 "$archive" | tee "$archive.sha256")
