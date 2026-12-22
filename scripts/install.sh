#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $(uname -m) != arm64 || $(sw_vers -productVersion | cut -d. -f1) -lt 26 ]]; then
  echo '需要 Apple 芯片、macOS 26 或更高版本。请使用原生终端。' >&2
  exit 1
fi
if ! sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) || [[ ${sdk%%.*} -lt 26 ]]; then
  echo '请安装或更新 Xcode Command Line Tools（macOS 26 SDK 或以上）：xcode-select --install' >&2
  exit 1
fi

destination=${TALKIN_INSTALL_DIR:-$HOME/Applications}
target="$destination/Talkin.app"
if [[ -e $target || -L $target ]]; then
  echo "已存在 $target。请先退出 Talkin 并将旧应用移到废纸篓，个人记录不会被删除。" >&2
  exit 1
fi

zsh scripts/build-app.sh
mkdir -p "$destination"
stage=$(mktemp -d "$destination/.talkin.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto dist/Talkin.app "$stage/Talkin.app"
codesign --verify --strict "$stage/Talkin.app"
mv -n "$stage/Talkin.app" "$destination/"
[[ ! -e $stage/Talkin.app ]] || exit 1
echo "安装完成：$target"
