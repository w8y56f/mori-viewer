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
  private struct Viewport {
    let zoom: CGFloat
    let offset: CGPoint
  }
  private var viewports: [URL: Viewport] = [:]
  private var imageURL: URL?
  var rememberZoom = true {
    didSet { if !rememberZoom { viewports.removeAll() } }
  }

  // Directory scans and Finder can use different aliases for the same folder.
  // Resolve only the parent so the key stays stable after a move or deletion.
  private func viewportKey(_ url: URL) -> URL {
    url.deletingLastPathComponent().resolvingSymlinksInPath()
      .appendingPathComponent(url.lastPathComponent, isDirectory: false)
  }

  func beginLoading(_ url: URL) {
    press = nil
    imageURL = viewportKey(url)
    // A cached preview can be smaller than the final image. Never save its clamped offset.
    zoom = nil
    offset = .zero
    refresh()
  }

  func finishLoading() {
    if hasImage, let imageURL, let saved = viewports[imageURL] {
      zoom = saved.zoom
      offset = saved.offset
    }
    refresh()
  }

  private func recordViewport() {
    guard rememberZoom, let imageURL else { return }
    viewports[imageURL] = zoom.map { Viewport(zoom: $0, offset: offset) }
  }

  func moveViewport(from url: URL, to destination: URL?) {
    let saved = viewports.removeValue(forKey: viewportKey(url))
    if let destination { viewports[viewportKey(destination)] = saved }
  }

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
    recordViewport()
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
    recordViewport()
  }
  override func scrollWheel(with e: NSEvent) {
    adjust(exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.15)), e)
  }
  override func magnify(with e: NSEvent) { adjust(1 + e.magnification, e) }
  override func mouseDragged(with e: NSEvent) {
    if let start = press {
      let point = convert(e.locationInWindow, from: nil)
      if hypot(point.x - start.point.x, point.y - start.point.y) <= 4 { return }
      press = nil
    }
    offset.x += e.deltaX
    offset.y -= e.deltaY
    refresh()
    recordViewport()
  }
  enum Edge: Int {
    case left, right, top, bottom

    var step: Int { self == .left || self == .top ? -1 : 1 }
    var symbol: String {
      switch self {
      case .left: return "chevron.left"
      case .right: return "chevron.right"
      case .top: return "chevron.up"
      case .bottom: return "chevron.down"
      }
    }
  }

  var availableEdges = Set<Edge>() {
    didSet {
      if oldValue != availableEdges { press = nil }
      updateHover()
    }
  }
  var onHover: ((Edge?) -> Void)?
  var onNavigate: ((Edge) -> Void)?
  private var tracking: NSTrackingArea?
  private var press: (point: CGPoint, edge: Edge)?
  private var hovered: Edge?
  private var lastBlankClick = false

  func blankEdge(at point: CGPoint) -> Edge? {
    guard !availableEdges.isEmpty, hasImage, bounds.contains(point) else { return nil }
    let x = point.x - bounds.midX - offset.x
    let y = point.y - bounds.midY - offset.y
    let halfWidth = base.width * scale / 2
    let halfHeight = base.height * scale / 2
    let dx = abs(x) - halfWidth
    let dy = abs(y) - halfHeight
    let horizontal: Edge = x < 0 ? .left : .right
    let vertical: Edge = y < 0 ? .bottom : .top
    let useX = dx > 6 && !availableEdges.isDisjoint(with: [.left, .right])
    let useY = dy > 6 && !availableEdges.isDisjoint(with: [.top, .bottom])
    if useX && useY {
      let marginX = bounds.width / 2 - halfWidth - (x < 0 ? -offset.x : offset.x)
      let marginY = bounds.height / 2 - halfHeight - (y < 0 ? -offset.y : offset.y)
      let edge = dx / marginX >= dy / marginY ? horizontal : vertical
      return availableEdges.contains(edge) ? edge : nil
    }
    if useX && availableEdges.contains(horizontal) { return horizontal }
    return useY && availableEdges.contains(vertical) ? vertical : nil
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect,
      .mouseEnteredAndExited, .mouseMoved, .cursorUpdate], owner: self)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseMoved(with event: NSEvent) { updateHover() }
  override func mouseEntered(with event: NSEvent) { updateHover() }
  override func cursorUpdate(with event: NSEvent) { updateHover() }
  override func mouseExited(with event: NSEvent) { setHover(nil) }

  private func updateHover() {
    guard !availableEdges.isEmpty, let window, window.isKeyWindow, let parent = superview else {
      setHover(nil)
      return
    }
    let point = window.mouseLocationOutsideOfEventStream
    let hit = parent.hitTest(parent.superview?.convert(point, from: nil) ?? point)
    setHover(hit === self ? blankEdge(at: convert(point, from: nil)) : nil)
  }

  private func setHover(_ edge: Edge?) {
    if edge != nil { NSCursor.pointingHand.set() }
    guard hovered != edge else { return }
    hovered = edge
    if edge == nil { NSCursor.arrow.set() }
    onHover?(edge)
  }

  private func pulse(_ edge: Edge, at point: CGPoint) {
    guard let layer else { return }
    let badge = CALayer()
    badge.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
    badge.position = point
    badge.cornerRadius = 22
    badge.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.85).cgColor
    let glyph = CALayer()
    glyph.frame = badge.bounds.insetBy(dx: 12, dy: 12)
    glyph.backgroundColor = NSColor.white.cgColor
    let mask = CALayer()
    mask.frame = glyph.bounds
    mask.contents = NSImage(systemSymbolName: edge.symbol, accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 28, weight: .bold))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    mask.contentsGravity = .resizeAspect
    glyph.mask = mask
    badge.addSublayer(glyph)
    layer.addSublayer(badge)
    CATransaction.begin()
    CATransaction.setCompletionBlock { badge.removeFromSuperlayer() }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    fade.duration = 0.28
    badge.opacity = 0
    badge.add(fade, forKey: "fade")
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let expand = CABasicAnimation(keyPath: "transform.scale")
      expand.fromValue = 24.0 / 44
      expand.toValue = 1
      expand.duration = 0.28
      badge.add(expand, forKey: "expand")
    }
    CATransaction.commit()
  }

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    press = blankEdge(at: point).map { (point, $0) }
    if event.clickCount == 2 && press == nil && !lastBlankClick {
      reset(zoom == nil ? 1 : nil)
    }
    lastBlankClick = press != nil
  }

  override func mouseUp(with event: NSEvent) {
    guard let start = press else { return }
    press = nil
    let point = convert(event.locationInWindow, from: nil)
    guard hypot(point.x - start.point.x, point.y - start.point.y) <= 4,
          blankEdge(at: point) == start.edge else { return }
    pulse(start.edge, at: point)
    onNavigate?(start.edge)
  }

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
    c.saveGState()
    defer { c.restoreGState() }
    // Keep the clip fixed to the canvas as the image pans and rotates.
    c.clip(to: bounds)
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
