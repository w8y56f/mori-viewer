import Cocoa
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct ImageFileVersion: Equatable {
  let inode: UInt64
  let device: UInt64
  let size: Int64
  let modified: Date

  init(_ url: URL) throws {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular,
      let inode = attributes[.systemFileNumber] as? NSNumber,
      let device = attributes[.systemNumber] as? NSNumber,
      let size = attributes[.size] as? NSNumber,
      let modified = attributes[.modificationDate] as? Date
    else { throw CocoaError(.fileReadUnsupportedScheme) }
    self.inode = inode.uint64Value
    self.device = device.uint64Value
    self.size = size.int64Value
    self.modified = modified
  }
}

enum RotationSupport: Int {
  case supported = 1, singleFrame, singlePage, unavailable

  static func type(for ext: String) -> UTType? {
    switch ext.lowercased() {
    case "jpg", "jpeg", "jfif", "jpe": return .jpeg
    case "bmp": return .bmp
    case "heic": return .heic
    case "png": return .png
    case "tif", "tiff": return .tiff
    default: return nil
    }
  }

  init(_ ext: String) {
    switch Self.type(for: ext) {
    case .png, .heic: self = .singleFrame
    case .tiff: self = .singlePage
    case nil: self = .unavailable
    default: self = .supported
    }
  }

  var label: String {
    switch self {
    case .supported: return t("支持", "Supported")
    case .singleFrame: return t("单帧", "Single frame")
    case .singlePage: return t("单页", "Single page")
    case .unavailable: return t("不支持", "Unsupported")
    }
  }

  var group: Int { self == .supported ? 1 : self == .unavailable ? 3 : 2 }
}

struct PendingRotation {
  let turns: Int
  let version: ImageFileVersion

  static func supports(_ url: URL) -> Bool {
    guard let type = RotationSupport.type(for: url.pathExtension),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
    return CGImageSourceGetType(source) as String? == type.identifier && CGImageSourceGetCount(source) == 1
  }

  func write(to url: URL) throws {
    guard try ImageFileVersion(url) == version else { throw SaveRotationError.fileChanged }
    let temporary = url.deletingLastPathComponent().appendingPathComponent(".mori-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temporary) }
    guard let type = RotationSupport.type(for: url.pathExtension) else { throw SaveRotationError.unsupported }
    if type == .heic || type == .tiff {
      try copyWithOrientation(from: url, to: temporary, type: type)
    } else {
      try encodeBitmap(from: url, to: temporary, type: type)
    }

    var failure: Error?
    var coordinationError: NSError?
    NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
      do {
        guard try ImageFileVersion(target) == version else { throw SaveRotationError.fileChanged }
        _ = try FileManager.default.replaceItemAt(target, withItemAt: temporary)
      } catch { failure = error }
    }
    if let coordinationError { throw coordinationError }
    if let failure { throw failure }
  }

  private func copyWithOrientation(from url: URL, to temporary: URL, type: UTType) throws {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetType(source) as String? == type.identifier,
      CGImageSourceGetCount(source) == 1,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    else { throw SaveRotationError.unsupported }

    // Compose clockwise quarter-turns with the original EXIF orientation, including reflections.
    let clockwise = [0, 6, 7, 8, 5, 2, 3, 4, 1]
    var orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
    guard (1...8).contains(orientation) else { throw SaveRotationError.unsupported }
    for _ in 0..<turns { orientation = clockwise[orientation] }

    guard let destination = CGImageDestinationCreateWithURL(
      temporary as CFURL, type.identifier as CFString, 1, nil
    ) else { throw CocoaError(.fileWriteUnknown) }
    let options = [kCGImageDestinationOrientation: orientation] as CFDictionary
    guard CGImageDestinationCopyImageSource(destination, source, options, nil),
      let saved = CGImageSourceCreateWithURL(temporary as CFURL, nil),
      let metadata = CGImageSourceCopyPropertiesAtIndex(saved, 0, nil) as? [CFString: Any],
      (metadata[kCGImagePropertyOrientation] as? Int ?? 1) == orientation
    else { throw CocoaError(.fileWriteUnknown) }
  }

  private func encodeBitmap(from url: URL, to temporary: URL, type: UTType) throws {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetType(source) as String? == type.identifier,
      CGImageSourceGetCount(source) == 1,
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw SaveRotationError.unsupported }

    var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    let orientation = properties[kCGImagePropertyOrientation] as? Int32 ?? 1
    let rotated = CIImage(cgImage: image)
      .oriented(forExifOrientation: (1...8).contains(orientation) ? orientation : 1)
      .oriented(forExifOrientation: [1, 6, 3, 8][turns])
    let context = CIContext(options: [.cacheIntermediates: false])
    guard let result = context.createCGImage(
      rotated, from: rotated.extent, format: image.bitsPerComponent > 8 ? .RGBA16 : .RGBA8,
      colorSpace: image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB))
    else { throw CocoaError(.fileWriteUnknown) }

    properties[kCGImagePropertyOrientation] = 1
    properties[kCGImagePropertyPixelWidth] = result.width
    properties[kCGImagePropertyPixelHeight] = result.height
    if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
      exif[kCGImagePropertyExifPixelXDimension] = result.width
      exif[kCGImagePropertyExifPixelYDimension] = result.height
      properties[kCGImagePropertyExifDictionary] = exif
    }
    if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
      tiff[kCGImagePropertyTIFFOrientation] = 1
      properties[kCGImagePropertyTIFFDictionary] = tiff
    }
    if type == .jpeg { properties[kCGImageDestinationLossyCompressionQuality] = 0.95 }

    guard let destination = CGImageDestinationCreateWithURL(
      temporary as CFURL, type.identifier as CFString, 1, nil
    ) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, result, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
  }
}

enum SaveRotationError: LocalizedError {
  case fileChanged, unsupported

  var errorDescription: String? {
    switch self {
    case .fileChanged: return t("图片已被外部修改，请重新打开后再编辑。", "The image changed on disk. Reopen it before editing.")
    case .unsupported: return t("此文件不支持保存旋转。", "This file does not support saving rotations.")
    }
  }
}

struct RotationBatch {
  let entries: [(key: URL, value: PendingRotation)]

  init(_ edits: [URL: PendingRotation]) {
    entries = edits.sorted { $0.key.path.localizedStandardCompare($1.key.path) == .orderedAscending }
  }

  func write(progress: (Int, URL) -> Void) -> [URL: String] {
    var failures = [URL: String]()
    for (index, entry) in entries.enumerated() {
      progress(index, entry.key)
      autoreleasepool {
        do { try entry.value.write(to: entry.key) }
        catch { failures[entry.key] = error.localizedDescription }
      }
    }
    return failures
  }
}

final class RotationReview: NSObject {
  let alert = NSAlert()
  private(set) var selected: URL?
  private let batch: RotationBatch

  init(batch: RotationBatch, failures: [URL: String], leavingImage: Bool) {
    self.batch = batch
    super.init()
    let count = batch.entries.count
    if !failures.isEmpty {
      alert.messageText = t("有 \(count) 张图片保存失败", "Couldn’t save \(count) image(s)")
    } else if leavingImage {
      alert.messageText = t("切换图片前保存旋转？", "Save rotation before switching images?")
    } else {
      alert.messageText = t("有 \(count) 张图片的旋转尚未保存", "Unsaved rotations in \(count) image(s)")
    }
    alert.informativeText = t("保存会覆盖原文件。双击文件名可返回查看。", "Saving replaces the originals. Double-click a filename to view it.")
    let rowHeight: CGFloat = failures.isEmpty ? 34 : 78
    let height = CGFloat(count) * rowHeight
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: min(height, 290)))
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .bezelBorder
    let document = NSView(frame: NSRect(x: 0, y: 0, width: 416, height: height))
    for (index, entry) in batch.entries.enumerated() {
      let y = height - CGFloat(index + 1) * rowHeight
      let name = NSTextField(labelWithString: entry.key.lastPathComponent)
      name.frame = NSRect(x: 8, y: y + rowHeight - 26, width: 317, height: 20)
      name.lineBreakMode = .byTruncatingMiddle
      name.toolTip = entry.key.path
      name.tag = index
      let gesture = NSClickGestureRecognizer(target: self, action: #selector(openFile))
      gesture.numberOfClicksRequired = 2
      name.addGestureRecognizer(gesture)
      document.addSubview(name)
      let angle = NSTextField(labelWithString: ["", "↻ 90°", "↻ 180°", "↺ 90°"][entry.value.turns])
      angle.frame = NSRect(x: 330, y: y + rowHeight - 26, width: 80, height: 20)
      angle.alignment = .right
      document.addSubview(angle)
      if let message = failures[entry.key] {
        let reason = NSTextField(wrappingLabelWithString: message)
        reason.frame = NSRect(x: 8, y: y + 2, width: 402, height: 46)
        reason.textColor = .systemRed
        reason.font = .systemFont(ofSize: 11)
        reason.toolTip = message
        document.addSubview(reason)
      }
    }
    scroll.documentView = document
    document.scroll(NSPoint(x: 0, y: max(0, height - scroll.contentSize.height)))
    alert.accessoryView = scroll
    let save = count == 1 ? t("保存", "Save") : t("全部保存", "Save All")
    alert.addButton(withTitle: failures.isEmpty ? save : t("重试", "Retry")).keyEquivalent = "\r"
    alert.addButton(withTitle: t("放弃修改", "Discard Changes"))
    alert.addButton(withTitle: t("取消", "Cancel")).keyEquivalent = "\u{1b}"
  }

  @objc private func openFile(_ gesture: NSClickGestureRecognizer) {
    guard let index = gesture.view?.tag else { return }
    selected = batch.entries[index].key
    NSApp.stopModal(withCode: .alertThirdButtonReturn)
  }
}
