# Mori Viewer

[简体中文](README.md) · English

Mori Viewer is a lightweight, native, single-window image viewer for macOS 14 or later.

## Viewing images

- Drop an image into the window or press ⌘O. Use the arrow keys, bottom toolbar, or on-image arrows to browse multiple images in the same folder. Home and End jump to the first and last image.
- Scroll or pinch to zoom, drag to pan, and double-click to switch between fitting the image and viewing it at actual size.
- Press ⌘R to rotate the view, Return to rename the file, or ⌘Delete to move it to the Trash.
- Images are sorted naturally by filename. Hidden files and subfolders are skipped. Reopen an image to refresh the folder listing.
- Supports JPG, PNG, WebP, GIF, HEIC, HEIF, BMP, and TIFF. Animated and multi-page images show the first frame or page. Decoding is capped at 16,384 pixels on the longest side.

## Window and settings

The window starts with a 940 × 680 pt content area. Mori Viewer remembers manual resizing and fits the restored window to available screen space. Opening or switching images keeps the window size stable.

Open Settings with ⌘, or the gear button to control title-bar image dimensions, Finder selection on close, and looping. Looping is on by default. At either end, wait for the message to disappear and press the same direction again to wrap around. The pin button keeps the window on top for the current session. About shows the version and build information.

## Development

With the Xcode toolchain, run `./build.sh`, then `open "build/Mori Viewer.app"`. The default build targets the host architecture, uses ad hoc signing, and runs outside App Sandbox.

Run `./install.sh` to build, install, and register the app at `/Applications/Mori Viewer.app`. Quit and reopen any running copy after installation. Run `bash test.sh` for the local smoke test, which creates temporary sample images and moves one sample to the Trash.

Run `./package.sh` to build a universal DMG. See the [release workflow](.agents/skills/mori-viewer-release/SKILL.md) for packaging and release details.
