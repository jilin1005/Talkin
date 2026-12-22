#!/bin/zsh
# Build and install Talkin into /Applications, and put `talkin` on PATH.
exec "$(dirname "$0")/build-app.sh" --install
