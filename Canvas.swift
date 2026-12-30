import Cocoa
import ImageIO

func decode(_ url: URL, limit: Int, dimensions: ((String) -> Void)? = nil) -> CGImage? {
  guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
  if let dimensions,
     let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
     let w = meta[kCGImagePropertyPixelWidth] as? Int,
     let h = meta[kCGImagePropertyPixelHeight] as? Int {
    let orientation = meta[kCGImagePropertyOrientation] as? Int ?? 1
    dimensions((5...8).contains(orientation) ? "\(h) × \(w)" : "\(w) × \(h)")
  }
  return CGImageSourceCreateThumbnailAtIndex(
    source, 0,
    [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: limit,
    ] as CFDictionary)
}

class Canvas: NSView {
  var bitmap: CGImage?
  var message = ""
  var angle = 0
  var zoom: CGFloat?
  var offset = CGPoint.zero
  var changed = {}
  var dropped: (URL) -> Void = { _ in }
  var base: CGSize {
    guard let b = bitmap else { return .zero }
    let d = window?.backingScaleFactor ?? 1
    let w = CGFloat(b.width) / d
    let h = CGFloat(b.height) / d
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
    guard bitmap != nil else { return }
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
  override func draw(_ rect: NSRect) {
    NSColor(white: 0.105, alpha: 1).setFill()
    bounds.fill()
    guard let b = bitmap, let c = NSGraphicsContext.current?.cgContext else {
      let s = NSAttributedString(
        string: message,
        attributes: [.foregroundColor: NSColor.lightGray, .font: NSFont.systemFont(ofSize: 16)])
      s.draw(at: NSPoint(x: bounds.midX - s.size().width / 2, y: bounds.midY))
      return
    }
    c.translateBy(x: bounds.midX + offset.x, y: bounds.midY + offset.y)
    c.rotate(by: -CGFloat(angle) * CGFloat.pi / 2)
    let f = scale / (window?.backingScaleFactor ?? 1)
    let w = CGFloat(b.width) * f
    let h = CGFloat(b.height) * f
    c.interpolationQuality = scale > 4 ? .none : .high
    c.draw(b, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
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
