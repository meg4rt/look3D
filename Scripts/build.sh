#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
config=${1:-Release}
xcodebuild -quiet -project look3D.xcodeproj -scheme look3D -configuration "$config" -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build
if [ "$config" = Release ]; then
    mkdir -p dist
    ditto .build/xcode/Build/Products/Release/look3D.app dist/look3D.app
    codesign --verify --deep --strict dist/look3D.app
fi
