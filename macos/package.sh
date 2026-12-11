#!/bin/bash
# Package an already compiled Release build against the official universal Qt SDK.
set -euo pipefail
if [[ $# != 3 ]]; then echo "Usage: $0 BUILD_DIR QT_PREFIX OUTPUT_ZIP" >&2; exit 2; fi
root=$(cd "$(dirname "$0")/.." && pwd)
build=$(cd "$1" && pwd)
qt=$(cd "$2" && pwd)
output=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")
stage=$(mktemp -d)
trap 'rm -R "$stage"' EXIT
app="$stage/Folio.app"
ditto "$build/Folio.app" "$app"
res="$app/Contents/Resources"
mkdir -p "$res/licenses" "$stage/Folio.iconset"
# Generate the Dock icon from Folio's own vector artwork.
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=
        if [[ $scale == 2 ]]; then suffix=@2x; fi
        rsvg-convert -w "$((size * scale))" -h "$((size * scale))" "$root/share/folio.svg" \
            -o "$stage/Folio.iconset/icon_${size}x${size}${suffix}.png"
    done
done
iconutil -c icns "$stage/Folio.iconset" -o "$res/Folio.icns"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIconFile Folio.icns' "$app/Contents/Info.plist"
cp "$root/LICENSE" "$res/licenses/Folio.txt"
cp -R "$root/macos/licenses/." "$res/licenses/"
cp "$root/macos/RUNTIME.md" "$res/licenses/"
for component in qtbase qtdeclarative qtsvg qtpdf qtmultimedia qtimageformats; do
    cp "$qt/sbom/$component"-*.source.spdx "$res/licenses/"
done
"$qt/bin/macdeployqt" "$app" "-qmldir=$root/src" -appstore-compliant
# Use Apple's media codecs. Qt Quick LocalStorage needs only SQLite.
rm -f "$app/Contents/PlugIns/multimedia/libffmpegmediaplugin.dylib"
find "$app/Contents/PlugIns/sqldrivers" -name '*.dylib' ! -name libqsqlite.dylib -delete
find "$app/Contents/Frameworks" -maxdepth 1 \( -name 'libav*.dylib' -o -name 'libsw*.dylib' \) -delete
# Omarchy's wallpaper catalog uses WebP. Verify its decoder ships in the app.
test -f "$app/Contents/PlugIns/imageformats/libqwebp.dylib"
python3 "$root/macos/check-bundle.py" "$app"
# Sign nested code from the inside out without a hardened runtime library restriction.
# A distributor with a Developer ID can sign and notarize the resulting bundle.
find "$app/Contents" -type f \( -name '*.dylib' -o -name '*.so' \) -exec codesign -f -s - {} \;
find "$app/Contents" -depth -type d -name '*.framework' -exec codesign -f -s - {} \;
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent --norsrc "$app" "$output"
