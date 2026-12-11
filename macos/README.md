# Folio on macOS

The macOS port uses Folio’s upstream Qt Quick interface, views, keyboard navigation and preview window. Open **Folio.app** directly, or press **⌘ ⇧ F** in Omarchyfy. Every copy follows the active Omarchyfy palette, including windows already open when the theme changes. The managed app keeps its preferences, bookmarks, recent files and thumbnails inside the profile. Standalone copies keep their own settings.

The app uses Launch Services for Open With, Apple’s Trash, and the mounted volumes under `/Volumes`. Folio can put back files it moved to Trash. macOS owns its application Open and Save panels. Linux disk formatting, image burning, GVfs/SFTP, and the XDG file chooser service are outside the macOS port.

The path bar sits at the top of the window with Help, View and Sort at its right edge. Drag the empty space in the header to move a floating window. Alt + Left and Alt + Right navigate history.

Inside Folio, **Control + L** edits the path. **Control + 1**, **2** and **3** switch among columns, list and grid. Command stays available for Omarchyfy workspace shortcuts.

## Building

Install the official universal Qt 6.10.3 macOS SDK with Qt Multimedia, Qt PDF and Qt Image Formats. The build machine needs Apple’s developer tools, CMake, Ninja, Python 3.9 or later, and librsvg’s `rsvg-convert` for the application icon.

```sh
cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH="$QT_PREFIX" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 '-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64'
cmake --build build
ctest --test-dir build --output-on-failure
macos/package.sh build "$QT_PREFIX" Folio-macOS-universal.zip
```

The macOS test creates disposable files and checks folder creation, clipboard copy and paste, rename, native application discovery, Trash and Put Back. Packaging bundles the Qt runtime, verifies both architectures and their dynamic library paths, and ad-hoc signs the bundle. This release has no Apple notarization. See [runtime sources and licenses](RUNTIME.md).
