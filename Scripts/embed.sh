#!/bin/bash
set -eu
target="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$target"
resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$resources"
cp "$SRCROOT/LICENSE" "$resources/look3D-LICENSE.txt"
for lib in "$SRCROOT"/Vendor/occt/lib/*.7.9.dylib "$SRCROOT/Vendor/lib3mf-2.5.0-Darwin/lib/lib3mf.2.dylib"; do
    dest="$target/$(basename "$lib")"
    if [ ! -f "$dest" ] || [ "$lib" -nt "$dest" ]; then
        cp -L "$lib" "$dest"
        /usr/bin/codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$dest"
    fi
done
