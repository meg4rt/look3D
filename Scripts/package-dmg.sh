#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/look3D.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
arch=$(lipo -archs "$app/Contents/MacOS/look3D" | tr ' ' '-')
filename="look3D-$version-macOS-$arch.dmg"
codesign --verify --deep --strict "$app"
work=$(mktemp -d "$PWD/dist/.package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/volume"
ditto "$app" "$work/volume/look3D.app"
ln -s /Applications "$work/volume/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "look3D $version" -srcfolder "$work/volume" "$work/$filename"
hdiutil verify -quiet "$work/$filename"
mv -f "$work/$filename" "dist/$filename"
printf '%s\n' "dist/$filename"
