#!/bin/bash
# Run after Scripts/build.sh Release and Scripts/probe.sh, from any directory.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/probe" "$work/triangle.stl" "$work/binary.stl"; rmdir "$work"' EXIT
python3 - "$work" <<'PY'
from pathlib import Path
import struct, sys
folder = Path(sys.argv[1])
(folder / 'triangle.stl').write_text('solid test\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid test\n')
(folder / 'binary.stl').write_bytes(bytes(80) + struct.pack('<I12fH', 1, 0,0,1, 0,0,0, 1,0,0, 0,1,0, 0))
PY
# System tools may strip DYLD_* overrides. Point the test binary at the shipped libraries.
cp .build/probe "$work/probe"
install_name_tool -rpath "${OCCT_ROOT:-$PWD/Vendor/occt}/lib" "$PWD/dist/look3D.app/Contents/Frameworks" \
    -delete_rpath "$PWD/Vendor/lib3mf-2.5.0-Darwin/lib" "$work/probe"
codesign --force --sign - "$work/probe"
export MallocStackLogging=1
for sample in "$work/triangle.stl" "$work/binary.stl"; do
    /usr/bin/leaks --noContent --atExit -- "$work/probe" "$sample"
done
