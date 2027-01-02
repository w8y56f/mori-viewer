# Mori Viewer

[简体中文](README.md) · English

Mori Viewer is a lightweight, native, single-window image viewer for macOS 14 or later.

## Viewing images

- Drop an image into the window or press ⌘O. Use the arrow keys, bottom toolbar, or on-image arrows to browse multiple images in the same folder. Home and End jump to the first and last image.
- Scroll or pinch to zoom, drag to pan, and double-click to switch between fitting the image and viewing it at actual size.
- Press ⌘R to rotate the view, Return to rename the file, or ⌘Delete to move it to the Trash.
- Images are sorted naturally by filename. Hidden files and subfolders are skipped. Reopen an image to refresh the folder listing.
- Open Settings → Formats & Associations to sort and filter supported extensions by column. Animated GIFs play automatically. Press Space to pause or resume. Multi-page images show the first page. ICO, ICNS and CUR use the largest image. SVG uses native vector drawing. PSD, EXR and camera RAW previews are capped at 4,096 pixels on the longest side. RAW compatibility depends on macOS and the camera model. Other raster images are capped at 16,384 pixels.

## Window and settings

The window starts with a 940 × 680 pt content area. Mori Viewer remembers manual resizing and fits the restored window to available screen space. Opening or switching images keeps the window size stable.

Click ⓘ in the lower-right corner or press ⌘I to see file size, dates, dimensions, aspect ratio and Finder tags. The panel updates as you browse and remembers its visibility across launches.

Enable “Click empty space around the image to navigate” in Settings → General to browse using the selected directions. This option is off by default.

Choose left/right, up/down, or both in Settings → General → Navigation. Left or Up goes back, and Right or Down goes forward. The canvas arrows and toolbar follow this choice. Resetting shortcuts restores left/right navigation. Right-click the canvas to toggle image metadata or open Settings.

Open Settings with ⌘, or the gear button to control title-bar image dimensions, Finder selection on close, and looping. Looping is on by default. At either end, wait for the message to disappear and press the same direction again to wrap around. The pin button keeps the window on top for the current session. About shows the version and build information.

## Development

With the Xcode toolchain, run `./build.sh`, then `open "build/Mori Viewer Dev.app"`. The default build targets the host architecture, uses ad hoc signing, and runs outside App Sandbox.

Run `./install.sh` to build, install, and register the app at `/Applications/Mori Viewer Dev.app`. Quit and reopen any running copy after installation. Run `bash test.sh` for the local smoke test, which creates temporary sample images and moves one sample to the Trash.

Run `./package.sh` to build a universal DMG. See the [release workflow](.agents/skills/mori-viewer-release/SKILL.md) for packaging and release details.

Hover over the title to see the path with ~ for your home folder. Press ⌘⌥C or click the copy button for the absolute path. Filter by rotation saving in Formats & Associations. Saving supports JPEG, standard BMP, single-frame PNG and HEIC, and single-page TIFF.

Hover over a button for its shortcut or open Settings → Shortcuts for the full list. Zoom in with =, ⌘= or ⌘+, and out with - or ⌘-. Rotate clockwise with ⌘R, counterclockwise with ⌘⇧R, and save the rotation with ⌘S.

By default, ⌘0 restores actual size. Use the toolbar to fit the image to the window. In Settings → Shortcuts, click a binding and press new keys, click × to clear it, or choose Restore Default Shortcuts to reset all bindings.

An orange dot marks an unsaved rotation. Browse freely by default. When closing or quitting, review filenames and angles, double-click a name to return to it, or choose Save All, Discard Changes or Cancel. Retry processes only failed files. “Ask to save before switching images” is off by default and disabled with automatic saving. Renames take effect immediately.

The orange Dev app uses independent preferences. Run `./install.sh dev` or `./install.sh` to update Dev. Use `./install.sh release` to install the release variant from the current source. `./package.sh` creates a universal release DMG.

To test an image, open Mori Viewer Dev and drag the file into its window.
