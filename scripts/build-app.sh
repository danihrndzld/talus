#!/bin/zsh
# Builds dist/Talus.app. Set UNIVERSAL=1 to include Intel Macs. Set SIGN_ID to a Developer ID to sign it for other Macs; the default signature works only on this one.
set -euo pipefail
cd "${0:h}/.."
args=(-c release --product Talus); [[ -z ${UNIVERSAL:-} ]] || args+=(--arch arm64 --arch x86_64)
swift build $args
bin="$(swift build $args --show-bin-path)/Talus"
[[ -x $bin ]] || bin=.build/out/Products/Release/Talus
app=dist/Talus.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
scripts/stamp-sdk.sh "$bin" "$app/Contents/MacOS/Talus"
cp Sources/TalusCore/Resources/Talus.metal "$app/Contents/Resources/"
cp scripts/Info.plist "$app/Contents/"
set_dir=$(mktemp -d)/AppIcon.iconset; mkdir -p "$set_dir"
for s in 16 32 128 256 512; do sips -z $s $s assets/talus-icon.png --out "$set_dir/icon_${s}x${s}.png" >/dev/null; sips -z $((s*2)) $((s*2)) assets/talus-icon.png --out "$set_dir/icon_${s}x${s}@2x.png" >/dev/null; done
iconutil -c icns "$set_dir" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign "${SIGN_ID:--}" "$app"
echo "$app"
