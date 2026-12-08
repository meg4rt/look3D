#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
occt="$PWD/Vendor/occt"; three="$PWD/Vendor/lib3mf-2.5.0-Darwin"
mkdir -p .build/smoke
for src in Core/*.cpp; do clang++ -std=c++17 -O2 -w -mmacosx-version-min=14 -I"$occt/include/opencascade" -I"$three/include/Bindings/Cpp" -c "$src" -o ".build/smoke/$(basename "$src").o"; done
for src in Core/MiniZip/*.c; do clang -O2 -mmacosx-version-min=14 -c "$src" -o ".build/smoke/$(basename "$src").o"; done
swiftc -O -target arm64-apple-macos14 -module-cache-path .build/modules -import-objc-header Core/Bridge.h Core/PackagePreview.swift Viewport/{Scene,MetalViewport}.swift Tests/viewport-smoke.swift .build/smoke/*.o -L"$occt/lib" -L"$three/lib" -Xlinker -rpath -Xlinker "$occt/lib" -Xlinker -rpath -Xlinker "$three/lib" -lc++ -lz -l3mf -lTKDESTEP -lTKDESTL -lTKXCAF -lTKMesh -lTKBRep -lTKTopAlgo -lTKLCAF -lTKCAF -lTKMath -lTKernel -o .build/viewport-smoke
.build/viewport-smoke "$@"
