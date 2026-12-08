#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
# OCCT 7.9.3 leaves the STL merge map's bucket array allocated on destruction.
source_dir=Vendor/OCCT-7_9_3
map_patch="$PWD/Scripts/patches/occt-7.9.3-merged-nodes-map.patch"
if patch -d "$source_dir" -p1 -F0 -f -C < "$map_patch" >/dev/null 2>&1; then
    patch -d "$source_dir" -p1 -F0 -f < "$map_patch"
elif ! patch -d "$source_dir" -p1 -F0 -f -R -C < "$map_patch" >/dev/null 2>&1; then
    echo 'OCCT sources do not match the STL merge-map patch' >&2
    exit 1
fi
args=()
for module in FoundationClasses ModelingData ModelingAlgorithms Visualization ApplicationFramework DataExchange DETools Draw; do args+=("-DBUILD_MODULE_${module}=OFF"); done
cmake -S Vendor/OCCT-7_9_3 -B .build/occt -G Ninja -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_INSTALL_PREFIX="$PWD/Vendor/occt" -DINSTALL_DIR="$PWD/Vendor/occt" -DUSE_FREETYPE=OFF -DUSE_TBB=OFF -DUSE_OPENGL=OFF -DUSE_XLIB=OFF -DBUILD_ADDITIONAL_TOOLKITS='TKDESTEP TKDESTL' "${args[@]}"
cmake --build .build/occt --parallel "${BUILD_JOBS:-12}"
cmake --install .build/occt
