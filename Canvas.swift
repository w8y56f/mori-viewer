import Cocoa
import ImageIO

func loadSVG(_ url: URL) -> NSImage? {
  guard let data = try? Data(contentsOf: url), let image = NSImage(data: data),
        image.size.width.isFinite, image.size.height.isFinite,
        image.size.width > 0, image.size.height > 0 else { return nil }
  image.cacheMode = .never
  return image
}

private func imageSource(_ url: URL) -> CGImageSource? {
  guard url.pathExtension.lowercased() == "cur" else {
    return CGImageSourceCreateWithURL(url as CFURL, nil)
  }
  // CUR uses ICO directory entries with hotspot coordinates instead of planes and bit depth.
  guard var data = try? Data(contentsOf: url), data.count >= 6,
        data.starts(with: [0,0,2,0]) else { return nil }
  let count = Int(data[4]) + 256 * Int(data[5])
  guard count > 0, data.count >= 6 + count * 16 else { return nil }
  data[2] = 1
  for entry in 0..<count {
    let start = 6 + entry * 16 + 4
    data.replaceSubrange(start..<start+4, with: [1,0,0,0])
  }
  return CGImageSourceCreateWithData(data as CFData, nil)
}

private func iconArea(_ source: CGImageSource, _ index: Int) -> Double {
  let meta = CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [CFString: Any]
  return (meta?[kCGImagePropertyPixelWidth] as? Double ?? 0) *
         (meta?[kCGImagePropertyPixelHeight] as? Double ?? 0)
}

func decode(_ url: URL, limit: Int, dimensions: ((String) -> Void)? = nil) -> CGImage? {
  guard let source = imageSource(url), CGImageSourceGetCount(source) > 0 else { return nil }
  let ext = url.pathExtension.lowercased()
  let icon = ["ico","icns","cur"].contains(ext)
  let index = icon ? (0..<CGImageSourceGetCount(source)).max {
    iconArea(source,$0) < iconArea(source,$1)
  } ?? 0 : 0
  let raw = ["dng","cr2","cr3","nef","arw"].contains(ext)
  let preview = raw || ["psd","exr"].contains(ext)
  if let dimensions,
     let meta = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
     let w = meta[kCGImagePropertyPixelWidth] as? Int,
     let h = meta[kCGImagePropertyPixelHeight] as? Int {
    let orientation = meta[kCGImagePropertyOrientation] as? Int ?? 1
    dimensions((5...8).contains(orientation) ? "\(h) × \(w)" : "\(w) × \(h)")
  }
  func thumbnail(force: Bool) -> CGImage? {
    let mode = force ? kCGImageSourceCreateThumbnailFromImageAlways : kCGImageSourceCreateThumbnailFromImageIfAbsent
    return CGImageSourceCreateThumbnailAtIndex(source, index, [
      mode: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: preview ? min(limit, 4096) : limit
    ] as CFDictionary)
  }
  if raw {
    let embedded = CGImageSourceCreateThumbnailAtIndex(source, index, [
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: min(limit, 4096)
    ] as CFDictionary)
    if limit <= 1600 { return embedded }
    if let embedded, max(embedded.width, embedded.height) >= 1600 { return embedded }
    return thumbnail(force: true) ?? embedded
  }
  return thumbnail(force: true) ?? (preview ? thumbnail(force: false) : nil)
}

class Canvas: NSView {
  var contextMenu: (() -> NSMenu?)?

  override func menu(for event: NSEvent) -> NSMenu? {
    contextMenu?()
  }

  var bitmap: CGImage?
  var vector: NSImage?
  var hasImage: Bool { bitmap != nil || vector != nil }
  private var imageSize: CGSize {
    if let vector { return vector.size }
    guard let bitmap else { return .zero }
    return CGSize(width: bitmap.width, height: bitmap.height)
  }
  var message = ""
  var angle = 0
  var zoom: CGFloat?
  var offset = CGPoint.zero
  var changed = {}
  var dropped: (URL) -> Void = { _ in }
  var base: CGSize {
    let size = imageSize
    let d = window?.backingScaleFactor ?? 1
    let w = size.width / d
    let h = size.height / d
    return angle % 2 == 0 ? CGSize(width: w, height: h) : CGSize(width: h, height: w)
  }
  var scale: CGFloat {
    zoom ?? min(1, bounds.width / max(1, base.width), bounds.height / max(1, base.height))
  }
  func refresh() {
    let x = max(0, (base.width * scale - bounds.width) / 2)
    let y = max(0, (base.height * scale - bounds.height) / 2)
    offset.x = min(x, max(-x, offset.x))
    offset.y = min(y, max(-y, offset.y))
    needsDisplay = true
    changed()
  }
  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    refresh()
  }
  override func viewDidChangeBackingProperties() { refresh() }
  func reset(_ value: CGFloat? = nil) {
    zoom = value
    offset = .zero
    refresh()
  }
  func adjust(_ factor: CGFloat, _ event: NSEvent? = nil) {
    guard hasImage else { return }
    let old = scale
    let p =
      event.map { convert($0.locationInWindow, from: nil) }
      ?? CGPoint(x: bounds.midX, y: bounds.midY)
    zoom = min(32, max(0.01, old * factor))
    offset.x += (p.x - bounds.midX - offset.x) * (1 - scale / old)
    offset.y += (p.y - bounds.midY - offset.y) * (1 - scale / old)
    refresh()
  }
  override func scrollWheel(with e: NSEvent) {
    adjust(exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.15)), e)
  }
  override func magnify(with e: NSEvent) { adjust(1 + e.magnification, e) }
  override func mouseDragged(with e: NSEvent) {
    offset.x += e.deltaX
    offset.y -= e.deltaY
    refresh()
  }
  override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { reset(zoom == nil ? 1 : nil) } }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
  override func draw(_ rect: NSRect) {
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    NSColor(white: dark ? 0.105 : 0.95, alpha: 1).setFill()
    bounds.fill()
    guard hasImage, let c = NSGraphicsContext.current?.cgContext else {
      let s = NSAttributedString(
        string: message,
        attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 16)])
      s.draw(at: NSPoint(x: bounds.midX - s.size().width / 2, y: bounds.midY))
      return
    }
    c.translateBy(x: bounds.midX + offset.x, y: bounds.midY + offset.y)
    c.rotate(by: -CGFloat(angle) * CGFloat.pi / 2)
    let f = scale / (window?.backingScaleFactor ?? 1)
    let w = imageSize.width * f
    let h = imageSize.height * f
    let destination = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
    if let vector {
      vector.draw(in: destination)
    } else if let bitmap {
      c.interpolationQuality = scale > 4 ? .none : .high
      c.draw(bitmap, in: destination)
    }
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard
      let url = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first
    else { return false }
    dropped(url)
    return true
  }
}
