# look3D

[简体中文](README.zh-CN.md)

look3D is a native, read-only 3D file viewer for macOS. Press **Space** in Finder to inspect a model, or open it in look3D to explore an assembly one part at a time. Models are read and rendered on your Mac, including when you’re offline.

**Requirements:** Apple Silicon (M-series), macOS 14 or later. The release DMG contains the app, its Quick Look extension and its native libraries. No Homebrew installation or developer account is needed to run it. The current build is arm64 only. It has been tested on macOS 27.2.1; macOS 14 is the deployment target and has not yet been tested on hardware.

## What you can open

| Format | What the viewer shows |
| --- | --- |
| STL (`.stl`) | ASCII and binary meshes, including files containing multiple solids. Dimensions are shown in **model units** because STL does not specify a length unit. |
| STEP (`.step`, `.stp`) | Parts and assemblies embedded in a single file, with their names, placements and available part or face colors. Dimensions are shown in millimeters. |
| 3MF (`.3mf`) | Objects placed on the build plate, nested components, shared meshes, basic materials, face colors and Bambu Studio filament colors. Supports references across model parts inside a Production Extension package. Dimensions are shown in millimeters. |

Each file opens in its own window. The part tree lets you select and hide individual instances while keeping the rest of the assembly visible. Repeated parts share mesh buffers. The information panel shows instance count, triangle count and the dimensions of the model’s axis-aligned bounding box. Textures, external STEP assembly files and slicer-specific print settings are outside the current scope.

## Install the release DMG

1. Open **Releases** on this repository’s GitHub page. Under **Assets**, download `look3D-1.1-macOS-arm64.dmg`.
2. Open the DMG and drag **look3D.app** onto the **Applications** shortcut. Eject the disk image and launch **look3D** from Applications.
3. **If macOS blocks the first launch**, dismiss the alert. Open **Apple menu → System Settings → Privacy & Security**, scroll down to **Security**, find the message for **look3D** and click **Open Anyway**. Authenticate if prompted and confirm that you want to open the app. This release uses an ad hoc signature and is not notarized by Apple. Grant this exception only for a copy you trust. The option appears after a blocked launch attempt. [Apple’s instructions](https://support.apple.com/en-us/102445)
4. To try Quick Look, select an STL, STEP or 3MF file in Finder and press **Space**. You can keep your existing default app for double-clicking files. If several apps provide previews for the same type, macOS chooses the provider.

## Inspect a model

| Action | Control |
| --- | --- |
| Open a file | **⌘O**, drop the file onto a look3D window, or use Finder’s **Open With → look3D** |
| Rotate | Drag in the viewport |
| Pan | Shift-drag or right-drag |
| Zoom | Scroll or pinch |
| Fit the entire model | **⌘0** or the fit button in the lower-right corner |
| Select or hide a part | Click the geometry or a row in the part tree. Click the eye next to a row to toggle visibility. |

Finder previews have a smaller resource budget than app windows. Interactive previews allow up to **1 million triangles** and **96 MiB of estimated mesh buffers**; repeated instances count toward the visible triangle limit. STL and STEP preview inputs are capped at 64 MiB and 32 MiB respectively. For a 3MF file that exceeds its geometry budget or 96 MiB of uncompressed model XML, look3D displays the embedded thumbnail when available. Open the file in the app to inspect the full model.

## Build from source

On an Apple Silicon Mac, install **Xcode** with its macOS SDK, **CMake** and **Ninja**. Open Xcode once to complete setup and select it under **Xcode → Settings → Locations → Command Line Tools**. If you use Homebrew, `brew install cmake ninja` installs the two build tools.

Clone the repository using its **Code** button, or download and extract the source ZIP. In Terminal, change to the directory containing `look3D.xcodeproj` and run:

```sh
./Scripts/bootstrap.sh
./Scripts/build.sh Release
open dist/look3D.app
```

The first command downloads and verifies Open CASCADE 7.9.3 and lib3mf 2.5.0, applies the project’s OCCT patch, then builds the required OCCT libraries. For a lighter build on a machine with limited memory, use `BUILD_JOBS=4 ./Scripts/bootstrap.sh`. The second command builds the app and extension, bundles the libraries and verifies the signature. For development, open `look3D.xcodeproj`, select the **look3D** scheme and **My Mac**, then press **⌘R**. The Xcode project is checked in. XcodeGen is only needed when regenerating it after editing `project.yml`.

To test the importer with the included fixtures, run:

```sh
./Scripts/probe.sh
python3 Tests/fixtures.py
```

To package the Release build for GitHub Releases, run:

```sh
./Scripts/package-dmg.sh
```

The script verifies `dist/look3D.app` and creates a compressed, read-only DMG in `dist/`. It reads the version and architecture from the app. Upload the resulting `.dmg` as a **Release asset**. [Test results and coverage](TESTING.md)

## License

look3D’s original code is licensed under the [MIT License](LICENSE). Third-party components retain their own licenses: [OCCT LGPL 2.1](Licenses/LICENSE_LGPL_21.txt) and [exception](Licenses/OCCT_LGPL_EXCEPTION.txt), [lib3mf BSD license](Licenses/lib3mf.txt), and [MiniZip’s zlib-style notice](Core/MiniZip/unzip.h).
