#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
export TALKIN_HOME="$PWD/.build/ui-check"
export TALKIN_UILANG=${TALKIN_UILANG:-zh}
mkdir -p "$TALKIN_HOME"
sources=(Sources/Talkin/*.swift)
swiftc -D DEBUG -parse-as-library ${sources:#Sources/Talkin/Main.swift} scripts/check-ui.swift -o "$TALKIN_HOME/talkin-check-ui"
"$TALKIN_HOME/talkin-check-ui" "$@"
