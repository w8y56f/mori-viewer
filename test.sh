#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
sed '/^app.run()/d' main.swift > "$tmp/main.swift"
cat >> "$tmp/main.swift" <<'SWIFT'
let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:300,pixelsHigh:200,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
for name in ["1.png","2.png","10.png",".hidden.png","other.txt"] {
    try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
}
func pump() { RunLoop.current.run(until:Date(timeIntervalSinceNow:0.4)) }
viewer.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
viewer.load(dir.appendingPathComponent("2.png"))
pump()
precondition(viewer.files.count == 3 && viewer.index == 1 && viewer.canvas.bitmap?.width == 300)
viewer.act(6)
precondition(viewer.current!.lastPathComponent == "10.png")
viewer.act(5)
pump()
viewer.act(3)
precondition(viewer.canvas.scale == 1.25)
func confirm(_ action:Int) {
    let timer = Timer(timeInterval:0.2,repeats:false) { _ in
        if action == 8 { (NSApp.modalWindow?.initialFirstResponder as? NSTextField)?.stringValue = "3" }
        NSApp.stopModal(withCode:.alertFirstButtonReturn)
    }
    RunLoop.main.add(timer,forMode:.modalPanel)
    viewer.act(action)
    pump()
}
confirm(8)
precondition(viewer.current!.lastPathComponent == "3.png")
confirm(9)
precondition(viewer.current!.lastPathComponent == "10.png" && !FileManager.default.fileExists(atPath:dir.appendingPathComponent("3.png").path))
print("PASS")
SWIFT
swiftc Canvas.swift WindowSizing.swift Settings.swift Updates.swift Shortcuts.swift Formats.swift Navigation.swift RotationSave.swift GIFPlayback.swift "$tmp/main.swift" -o "$tmp/test"
"$tmp/test" "$tmp"
rm -rf "$tmp"
