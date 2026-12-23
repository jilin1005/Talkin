#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/icons.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
icons="$work/AppIcon.iconset"
mkdir "$icons"
sips -s format png Resources/Brand/icon.svg --out Resources/Brand/icon-1024.png >/dev/null
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=''
    if [[ $scale == 2 ]]; then suffix='@2x'; fi
    sips -Z $((size * scale)) Resources/Brand/icon-1024.png --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$icons" -o Resources/AppIcon.icns
