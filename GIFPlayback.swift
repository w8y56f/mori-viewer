import Cocoa
import ImageIO

final class GIFPlayback {
  let source: CGImageSource
  let count: Int
  let repeats: Int?
  private var completed = 0
  private var index = 0
  private var paused = false
  private var next: (CGImage, Double)?
  private var timer: Timer?
  private weak var canvas: Canvas?

  init?(_ url: URL) {
    guard url.pathExtension.lowercased() == "gif",
      let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache:false] as CFDictionary),
      CGImageSourceGetCount(source) > 1 else { return nil }
    self.source = source
    count = CGImageSourceGetCount(source)
    let meta = CGImageSourceCopyProperties(source, nil) as? [CFString:Any]
    let gif = meta?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
    repeats = gif?[kCGImagePropertyGIFLoopCount] as? Int
  }

  func delay(_ frame: Int) -> Double {
    let meta = CGImageSourceCopyPropertiesAtIndex(source, frame, nil) as? [CFString:Any]
    let gif = meta?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
    let seconds = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
      ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
    return seconds > 0 ? seconds : 0.1
  }

  func start(on canvas: Canvas) {
    self.canvas = canvas
    prepare(after: delay(0))
  }

  func toggle() {
    paused.toggle()
    if !paused { advanceIfReady() }
  }

  deinit { timer?.invalidate() }

  // Hold only the displayed frame and one decoded successor.
  private func prepare(after seconds: Double) {
    let target = (index + 1) % count
    if target == 0 {
      guard let repeats, repeats == 0 || completed < repeats else { return }
      completed += 1
    }
    let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
      self?.timer = nil
      self?.advanceIfReady()
    }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
    DispatchQueue.global(qos: .userInitiated).async { [weak self, source] in
      guard self != nil, let frame = CGImageSourceCreateImageAtIndex(source, target,
        [kCGImageSourceShouldCacheImmediately:true] as CFDictionary) else { return }
      guard let delay = self?.delay(target) else { return }
      DispatchQueue.main.async { [weak self] in
        self?.next = (frame, delay)
        self?.advanceIfReady()
      }
    }
  }

  private func advanceIfReady() {
    guard !paused, timer == nil, let next, let canvas else { return }
    self.next = nil
    index = (index + 1) % count
    canvas.bitmap = next.0
    canvas.needsDisplay = true
    prepare(after: next.1)
  }
}
