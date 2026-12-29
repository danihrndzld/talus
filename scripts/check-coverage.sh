#!/bin/zsh
# Fails when the tests run fewer engine lines than the floor. Run `swift test --enable-code-coverage` first. Raise the floor when coverage goes up, never lower it.
set -euo pipefail
cd "${0:h}/.."
floor=${1:-90}
covered=$(jq '[.data[0].files[] | select(.filename | contains("/Sources/TalusCore/")) | .summary.lines] | (map(.covered) | add) * 100 / (map(.count) | add) | floor' "$(swift test --show-codecov-path)")
echo "The tests run $covered % of the engine lines. The floor is $floor %."
(( covered >= floor ))
