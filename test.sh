#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc Navigation.swift Tests/NavigationTests.swift -o "$tmp/navigation"
"$tmp/navigation"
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
UserDefaults.standard.set(true, forKey: "blankNavigation")
viewer.update()
let clickPoint = viewer.canvas.convert(NSPoint(x: 12, y: viewer.canvas.bounds.midY), to: nil)
func clickEvent(_ type: NSEvent.EventType, _ delta: CGFloat = 0) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: NSPoint(x: clickPoint.x + delta, y: clickPoint.y),
      modifierFlags: [], timestamp: 0, windowNumber: viewer.window.windowNumber,
      context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
}
viewer.canvas.mouseDown(with: clickEvent(.leftMouseDown))
viewer.canvas.mouseDragged(with: clickEvent(.leftMouseDragged, 8))
viewer.canvas.mouseUp(with: clickEvent(.leftMouseUp))
precondition(viewer.index == 1)
viewer.canvas.mouseDown(with: clickEvent(.leftMouseDown))
viewer.canvas.mouseUp(with: clickEvent(.leftMouseUp))
precondition(viewer.index == 0)
viewer.act(6)
UserDefaults.standard.removeObject(forKey: "blankNavigation")
pump()
precondition(viewer.canvas.availableEdges.isEmpty && viewer.index == 1)
let originallyHidden = viewer.inspector.isHidden
let frame = viewer.window.frame
if originallyHidden { viewer.act(22) }
viewer.window.setContentSize(NSSize(width: 520, height: 320))
pump()
precondition(viewer.inspector.frame.width == 200 && viewer.canvas.frame.width == 320)
precondition(viewer.bar.frame.maxX < 482)
precondition(viewer.inspector.rootView.metadata?.bytes == (try? Data(contentsOf: viewer.current!).count))
precondition(viewer.inspector.rootView.dimensions == "300 × 200")
precondition(ImageMetadata.ratio("300 × 200") == "3:2" && ImageMetadata.ratio("") == "—")
precondition(ShortcutStore.defaults[22] == [ShortcutKey("i", .command)])
let shortcuts = ShortcutStore.shared
shortcuts.reset()
let left = ShortcutKey("\u{f702}"), up = ShortcutKey("\u{f700}"), down = ShortcutKey("\u{f701}")
let menu = viewer.canvas.contextMenu!()!
precondition(menu.items.filter { !$0.isSeparatorItem }.map(\.tag) == [21,14,22,8,9,11])
precondition(menu.item(withTag: 22)?.keyEquivalent == "i")
precondition(menu.item(withTag: 11)?.keyEquivalent == ",")
let arrows = viewer.window.contentView!.subviews.compactMap { $0 as? NSButton }.filter { [5,6].contains($0.tag) }
precondition(arrows.count == 4 && arrows.filter { !$0.isHidden }.count == 2)
shortcuts.assign(ShortcutKey("a"), to: 5)
shortcuts.assign(up, to: 4)
let original = shortcuts.bindings
precondition(shortcuts.selectMode(.vertical) != nil && shortcuts.bindings == original && shortcuts.mode == .horizontal)
shortcuts.assign(nil, to: 4)
precondition(shortcuts.selectMode(.vertical) == nil)
precondition(shortcuts.action(for: up) == 5 && shortcuts.action(for: down) == 6 && shortcuts.action(for: left) == nil)
precondition(arrows.prefix(2).allSatisfy { $0.isHidden } && arrows.suffix(2).allSatisfy { !$0.isHidden })
precondition(shortcuts.selectMode(.both) == nil)
pump()
precondition(arrows.allSatisfy { !$0.isHidden })
precondition(viewer.buttons[5].frame.width == 46 && viewer.bar.frame.maxX < 482)
precondition(shortcuts.action(for: left) == 5 && shortcuts.action(for: ShortcutKey("a")) == 5)
let restored = ShortcutStore()
precondition(restored.mode == .both && restored.bindings == shortcuts.bindings)
shortcuts.reset()
precondition(shortcuts.mode == .horizontal && shortcuts.bindings == ShortcutStore.defaults)
viewer.window.setFrame(frame, display: false)
viewer.act(6)
precondition(viewer.current!.lastPathComponent == "10.png")
viewer.act(5)
pump()
precondition(viewer.inspector.rootView.url?.lastPathComponent == "2.png")
viewer.act(3)
viewer.act(22)
pump()
precondition(viewer.canvas.frame.width == viewer.window.contentView!.bounds.width)
viewer.act(22)
pump()
precondition(viewer.inspector.rootView.metadata?.bytes != nil)
if originallyHidden { viewer.act(22) }
precondition(viewer.canvas.scale == 1.25)
let a = dir.appendingPathComponent("1.png")
let b = dir.appendingPathComponent("2.png")
let probe = Canvas(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
probe.bitmap = viewer.canvas.bitmap
probe.beginLoading(a)
probe.setFrameSize(NSSize(width: 500, height: 400))
precondition(probe.blankEdge(at: CGPoint(x: 10, y: 200)) == nil)
probe.availableEdges = [.left, .right, .top, .bottom]
func edge(_ x: CGFloat, _ y: CGFloat) -> Canvas.Edge? { probe.blankEdge(at: CGPoint(x: x, y: y)) }
precondition(edge(94, 200) == nil && edge(93, 200) == .left && edge(420, 200) == .right)
precondition(edge(90, 380) == .top && edge(250, 10) == .bottom && edge(20, 20) == .left)
probe.angle = 1
precondition(edge(120, 200) == .left && edge(250, 340) == nil)
probe.angle = 0
probe.availableEdges = [.top, .bottom]
precondition(edge(20, 200) == nil && edge(20, 380) == .top)
probe.availableEdges = [.left, .right]
precondition(edge(250, 380) == nil && edge(20, 380) == .left)
probe.setFrameSize(NSSize(width: 100, height: 100))
probe.reset(2)
precondition(edge(10, 10) == nil)
probe.offset = CGPoint(x: 40, y: -30)
probe.adjust(1)
probe.beginLoading(b)
probe.finishLoading()
precondition(probe.zoom == nil && probe.offset == .zero)
probe.reset(1)
probe.beginLoading(a)
probe.finishLoading()
precondition(probe.zoom == 2 && probe.offset == CGPoint(x: 40, y: -30))
probe.setFrameSize(NSSize(width: 800, height: 600))
precondition(probe.offset == .zero)
probe.beginLoading(b)
probe.finishLoading()
precondition(probe.zoom == 1)
probe.rememberZoom = false
precondition(probe.zoom == 1)
probe.reset(3)
probe.rememberZoom = true
for url in [a, b] {
    probe.beginLoading(url)
    probe.finishLoading()
    precondition(probe.zoom == nil)
}
probe.reset(2)
probe.angle = 1
probe.reset()
probe.beginLoading(b)
probe.finishLoading()
precondition(probe.zoom == nil)
viewer.act(6)
viewer.act(5)
pump()
precondition(viewer.canvas.zoom == 1.25)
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
precondition(viewer.canvas.zoom == 1.25)
let renamed = viewer.current!
confirm(9)
viewer.canvas.beginLoading(renamed)
viewer.canvas.finishLoading()
precondition(viewer.canvas.zoom == nil)
precondition(viewer.current!.lastPathComponent == "10.png" && !FileManager.default.fileExists(atPath:dir.appendingPathComponent("3.png").path))
print("PASS")
SWIFT
swiftc Inspector.swift Canvas.swift WindowSizing.swift Settings.swift Updates.swift Shortcuts.swift Formats.swift Navigation.swift RotationSave.swift GIFPlayback.swift "$tmp/main.swift" -o "$tmp/test"
"$tmp/test" "$tmp"
