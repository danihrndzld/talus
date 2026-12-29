#!/bin/zsh
# Drives the real window, off screen, through the main journeys and leaves its pictures in the given folder. It uses an empty home folder, so your own scenes and settings stay as they are.
set -euo pipefail
cd "${0:h}/.."
out=${1:-$(mktemp -d)}; mkdir -p "$out"
swift build
CFFIXED_USER_HOME=$(mktemp -d) "$(swift build --show-bin-path)/Talus" -ApplePersistenceIgnoreState YES --self-check "$out"
