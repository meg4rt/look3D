#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p Vendor
fetch() {
    local artifact=$1 url=$2 digest=$3
    if [ ! -f "$artifact" ]; then curl --fail --location --retry 2 "$url" -o "$artifact"; fi
    echo "$digest  $artifact" | shasum -a 256 -c -
}
fetch Vendor/occt.tar.gz https://codeload.github.com/Open-Cascade-SAS/OCCT/tar.gz/refs/tags/V7_9_3 5ecf094ec6b12d5413dfb851d8c3590c354058aee556e32e408bdfbf8c357d57
fetch Vendor/lib3mf.zip https://github.com/3MFConsortium/lib3mf/releases/download/v2.5.0/lib3mf-2.5.0-Darwin.zip 29e45884051e7f7d38dcc8922c0996dc8c60a3d6136d33d01976b3522e7d14eb
if [ ! -d Vendor/OCCT-7_9_3 ]; then tar xzf Vendor/occt.tar.gz -C Vendor; fi
unzip -oq Vendor/lib3mf.zip -d Vendor
Scripts/build-occt.sh
