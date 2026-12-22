#!/bin/zsh
# Build Talkin (Talkin.app): menu bar app + the `talkin` CLI/MCP in one signed bundle.
#   scripts/build-app.sh            → dist/Talkin.app
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep -m1 'let version' Sources/Talkin/Main.swift | sed -E 's/.*"(.*)".*/\1/')
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
swift build -c release
APP=dist/Talkin.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/zh-Hans.lproj" "$APP/Contents/Resources/en.lproj"
cp .build/release/talkin "$APP/Contents/MacOS/talkin"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.jilin1005.Talkin</string>
  <key>CFBundleName</key><string>Talkin</string>
  <key>CFBundleDisplayName</key><string>Talkin</string>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>CFBundleExecutable</key><string>talkin</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSMicrophoneUsageDescription</key><string>Talkin uses the microphone to recognise and translate what you say. Audio is processed on this Mac and never uploaded or saved.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Talkin uses on-device speech recognition to turn the meeting into subtitles.</string>
  <key>NSAudioCaptureUsageDescription</key><string>Talkin needs to hear the other side of your meeting to show subtitles. Audio only; nothing is saved.</string>
  <key>NSHumanReadableCopyright</key><string>Talkin</string>
</dict></plist>
PLIST
cat > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'STR'
"CFBundleDisplayName" = "Talkin";
"CFBundleName" = "Talkin";
"NSMicrophoneUsageDescription" = "Talkin用麦克风识别你说的话并翻译。声音只在这台 Mac 上处理，不会上传或保存。";
"NSSpeechRecognitionUsageDescription" = "Talkin使用系统的本机语音识别，把通话内容转成字幕。";
"NSAudioCaptureUsageDescription" = "Talkin需要听到会议软件里对方的声音，才能显示字幕。只取声音，不保存音频。";
STR
cat > "$APP/Contents/Resources/en.lproj/InfoPlist.strings" <<'STR'
"CFBundleDisplayName" = "Talkin";
"CFBundleName" = "Talkin";
STR
cat > dist/entitlements.plist <<'ENT'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.device.audio-input</key><true/>
</dict></plist>
ENT
cp LICENSE "$APP/Contents/Resources/LICENSE"
IDENTITY=${SIGN_IDENTITY:--}
codesign --force --options runtime --entitlements dist/entitlements.plist -s "$IDENTITY" "$APP"
codesign --verify --strict "$APP" && echo "built $APP ($VERSION build $BUILD), signed by: ${IDENTITY:-ad-hoc}"

if [[ "${1:-}" == "--install" ]]; then
  pkill -f "/Applications/Talkin.app/Contents/MacOS/talkin" 2>/dev/null || true
  rm -rf /Applications/Talkin.app
  cp -R "$APP" /Applications/Talkin.app
  BIN="$(brew --prefix 2>/dev/null || echo /usr/local)/bin"
  ln -sf /Applications/Talkin.app/Contents/MacOS/talkin "$BIN/talkin"
  echo "installed /Applications/Talkin.app; $BIN/talkin -> app"
fi
