#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
occt=${OCCT_ROOT:-$PWD/Vendor/occt}
three="$PWD/Vendor/lib3mf-2.5.0-Darwin"
mkdir -p .build
clang++ -std=c++17 -O2 -mmacosx-version-min=14 -ICore -I"$occt/include/opencascade" -I"$three/include/Bindings/Cpp" Core/*.cpp Tests/probe.cpp -L"$occt/lib" -L"$three/lib" -Wl,-rpath,"$occt/lib" -Wl,-rpath,"$three/lib" -l3mf -lTKDESTEP -lTKDESTL -lTKXCAF -lTKMesh -lTKBRep -lTKTopAlgo -lTKLCAF -lTKCAF -lTKMath -lTKernel -o .build/probe
