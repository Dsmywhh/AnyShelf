#!/bin/bash
# Builds AnyShelf.app into ./build (ad-hoc signed, Apple silicon native).
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f Resources/AppIcon.icns ]; then
    (cd Icon && swift make_icon.swift icon_1024.png \
        && rm -rf AppIcon.iconset && mkdir AppIcon.iconset \
        && for s in 16 32 128 256 512; do
               sips -z $s $s icon_1024.png --out AppIcon.iconset/icon_${s}x${s}.png >/dev/null
               sips -z $((s*2)) $((s*2)) icon_1024.png --out AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
           done \
        && iconutil -c icns AppIcon.iconset -o ../Resources/AppIcon.icns && rm -rf AppIcon.iconset)
fi

swift build -c release

APP="build/AnyShelf.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/AnyShelf "$APP/Contents/MacOS/AnyShelf"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

echo "Built $(pwd)/$APP"
