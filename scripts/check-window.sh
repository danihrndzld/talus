#!/bin/zsh
# Drives the real window, off screen, through the main journeys and leaves its pictures in the given folder. It uses an empty home folder, so your own scenes and settings stay as they are.
set -euo pipefail
cd "${0:h}/.."
out=${1:-$(mktemp -d)}; mkdir -p "$out"
swift build
app=$(mktemp -d); built=$(swift build --show-bin-path)
scripts/stamp-sdk.sh "$built/Talus" "$app/Talus"; cp -R "$built/Talus_TalusCore.bundle" "$app/"
CFFIXED_USER_HOME=$(mktemp -d) "$app/Talus" -ApplePersistenceIgnoreState YES --self-check "$out"
