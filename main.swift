import SwiftUI
import Cocoa

enum Edition {
  case release, dev
  static let current: Edition = Bundle.main.bundleIdentifier == "com.stone.mori-viewer.dev" ? .dev : .release
  var name: String { self == .dev ? "Mori Viewer Dev" : "Mori Viewer" }
}

var chinese: Bool {
  switch UserDefaults.standard.string(forKey: "viewerLanguage") {
  case "zh-Hans": return true
  case "en": return false
  default: return Locale.preferredLanguages.first?.hasPrefix("zh") == true
  }
}
func t(_ zh: String, _ en: String) -> String { chinese ? zh : en }
func list(_ url: URL) throws -> [URL] {
  try FileManager.default.contentsOfDirectory(
    at: url.deletingLastPathComponent(), includingPropertiesForKeys: [.isDirectoryKey],
    options: .skipsHiddenFiles
  )
  .filter { PictureFormat.extensions.contains($0.pathExtension.lowercased()) && !$0.hasDirectoryPath }
  .sorted {
    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
  }
}

private struct TitleLayout {
  let showResolution: Bool
  let nameWidth: CGFloat
  let gap: CGFloat

  init(windowWidth: CGFloat, available: CGFloat, name: CGFloat, counter: CGFloat, resolution: CGFloat) {
    let compact = windowWidth < 900
    gap = counter == 0 ? 0 : (compact ? 5 : 10)
    let room = max(0, available - counter - gap)
    let reserved = resolution + (compact ? 8 : 20)
    showResolution = resolution > 0 && (windowWidth >= 650 || name + reserved <= room)
    nameWidth = min(name, max(0, room - (showResolution ? reserved : 0)))
  }
}

private final class TitlebarLabelContainer: NSView {
  private let label: NSTextField
  private let counter = NSTextField(labelWithString: "")
  private let resolution = NSTextField(labelWithString: "")
  var position = ""
  var dimensions = ""

  init(label: NSTextField, size: NSSize) {
    self.label = label
    super.init(frame: NSRect(origin: .zero, size: size))
    counter.font = label.font
    resolution.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    resolution.textColor = .secondaryLabelColor
    for field in [label, counter, resolution] {
      field.maximumNumberOfLines = 1
      addSubview(field)
    }
  }

  required init?(coder: NSCoder) { fatalError("Use init(label:size:)") }

  override var mouseDownCanMoveWindow: Bool { true }

  override func layout() {
    super.layout()
    let centerY: CGFloat
    if let close = window?.standardWindowButton(.closeButton), close.window === window, !close.isHidden {
      centerY = convert(NSPoint(x: close.bounds.midX, y: close.bounds.midY), from: close).y
    } else {
      centerY = bounds.midY
    }
    let width = window?.frame.width ?? bounds.width
    let compact = width < 900
    let countText = compact ? position.replacingOccurrences(of: " ", with: "") : position
    let sizeText = compact ? dimensions.replacingOccurrences(of: " ", with: "") : dimensions
    if counter.stringValue != countText { counter.stringValue = countText }
    if resolution.stringValue != sizeText { resolution.stringValue = sizeText }
    func measuredWidth(_ field: NSTextField) -> CGFloat {
      guard !field.stringValue.isEmpty else { return 0 }
      return ceil(field.attributedStringValue.size().width) + 6
    }
    let counterWidth = measuredWidth(counter)
    let resolutionWidth = measuredWidth(resolution)
    let layout = TitleLayout(windowWidth: width, available: bounds.width,
      name: measuredWidth(label), counter: counterWidth, resolution: resolutionWidth)
    func place(_ field: NSTextField, x: CGFloat, width: CGFloat) {
      let height = field.intrinsicContentSize.height
      field.frame = NSRect(x: x, y: centerY - height / 2, width: width, height: height)
    }
    place(label, x: 0, width: layout.nameWidth)
    place(counter, x: layout.nameWidth + layout.gap, width: counterWidth)
    resolution.isHidden = !layout.showResolution
    if layout.showResolution {
      place(resolution, x: bounds.width - resolutionWidth, width: resolutionWidth)
    }
  }
}

private final class ZoomPercentageButton: NSButton {
  private var hoverArea: NSTrackingArea?
  private var hovering = false
  private var caption = ""

  static func presentation(_ scale: CGFloat?) -> (String, Bool) {
    guard let scale else { return ("—", false) }
    guard abs(scale - 1) > 0.0000001 else { return ("100%", false) }
    let percent = scale * 100
    if percent.rounded() == 100 {
      let precise = String(format: "%.1f%%", percent)
      return (precise == "100.0%" ? (scale < 1 ? "<100%" : ">100%") : precise, true)
    }
    return (String(format: "%.0f%%", percent), true)
  }

  func display(_ scale: CGFloat?) {
    let (text, active) = Self.presentation(scale)
    guard text != caption || active != isEnabled else { return }
    caption = text
    if active != isEnabled {
      isEnabled = active
      window?.invalidateCursorRects(for: self)
    }
    refreshText()
  }

  private func refreshText() {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    attributedTitle = NSAttributedString(string: caption, attributes: [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
      .foregroundColor: isEnabled ? NSColor.controlAccentColor : NSColor.secondaryLabelColor,
      .underlineStyle: hovering && isEnabled ? NSUnderlineStyle.single.rawValue : 0,
      .paragraphStyle: style
    ])
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverArea { removeTrackingArea(hoverArea) }
    let area = NSTrackingArea(rect: .zero, options: [.activeInActiveApp, .mouseEnteredAndExited, .inVisibleRect],
                              owner: self, userInfo: nil)
    addTrackingArea(area)
    hoverArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    hovering = true
    refreshText()
  }

  override func mouseExited(with event: NSEvent) {
    hovering = false
    refreshText()
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: isEnabled ? .pointingHand : .arrow)
  }
}

class Viewer: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 940, height: 680),
    styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
  let canvas = Canvas()
  let bar = NSStackView()
  private let infoButton = NSButton(frame: .zero)
  let inspector = NSHostingView(rootView: ImageInspector())
  private var inspectorWidth: NSLayoutConstraint!
  private var toolWidths: [NSLayoutConstraint] = []
  private var metadata: ImageMetadata?
  private let metadataQueue = DispatchQueue(label: "viewer.metadata", qos: .userInitiated)
  private var metadataJob: DispatchWorkItem?

  private func layoutInspector() {
    guard let inspectorWidth, let width = window.contentView?.bounds.width else { return }
    inspectorWidth.constant = inspector.isHidden ? 0 : min(260, max(200, width * 0.34))
    let navigationWidth: CGFloat = ShortcutStore.shared.mode == .both ? 46 : 28
    // Allow room on both sides of the centered stack for the inspector toggle.
    let compact = width < 570
    bar.spacing = compact ? 1 : 3
    if buttons.count > 9 {
      for i in [4, 6, 9] { bar.setCustomSpacing(compact ? 4 : 8, after: buttons[i]) }
    }
    let gaps: CGFloat = compact ? 24 : 60
    let ordinaryWidth = min(28, floor((width - 92 - 56 - gaps - 2 * navigationWidth) / 13))
    for constraint in toolWidths {
      let tag = (constraint.firstItem as? NSButton)?.tag
      constraint.constant = tag == 5 || tag == 6 ? navigationWidth : ordinaryWidth
    }
  }

  private func renderInspector() {
    guard !inspector.isHidden else { return }
    inspector.rootView = ImageInspector(url: current, metadata: metadata, dimensions: dimensions) {
      [weak self] in self?.act(22)
    }
  }

  private func reloadInspector() {
    metadataJob?.cancel()
    metadata = nil
    renderInspector()
    guard !inspector.isHidden, let url = current else { return }
    let id = generation
    let job = DispatchWorkItem { [weak self] in
      let info = ImageMetadata(url: url)
      DispatchQueue.main.async {
        guard let self, self.generation == id, !self.inspector.isHidden else { return }
        self.metadata = info
        self.renderInspector()
      }
    }
    metadataJob = job
    metadataQueue.async(execute: job)
  }

  private func setInspector(_ visible: Bool) {
    inspector.isHidden = !visible
    infoButton.contentTintColor = visible ? .systemBlue : .secondaryLabelColor
    layoutInspector()
    reloadInspector()
  }

  private let zoomPercentage = ZoomPercentageButton(frame: .zero)
  let cache = NSCache<NSURL, NSImage>()
  let queue = OperationQueue()
  var buttons = [NSButton]()
  private var titleContainer: TitlebarLabelContainer?
  private let fileTitle = NSTextField(labelWithString: Edition.current.name)

  @objc private func renameFromTitle() {
    guard current != nil, NSApp.modalWindow == nil else { return }
    act(8)
  }
  private var sideArrows: [NSButton] = []
  var files = [URL]()
  var index = 0
  var current: URL? { files.indices.contains(index) ? files[index] : nil }
  var generation = 0
  private var pendingRotations: [URL: PendingRotation] = [:]
  private var loadingImage = false
  private var playback: GIFPlayback?
  private var displayedVersion: ImageFileVersion?
  private var saving = false
  private var skipRotationConfirmation = false
  private var autoSaveRotation: Bool {
    UserDefaults.standard.string(forKey: "rotationSaveMode") == "automatic"
  }

  private func rotateCurrentImage(clockwise: Bool) {
    guard let url = current, canvas.hasImage, !saving else { return }
    let turns = (canvas.angle + (clockwise ? 1 : 3)) % 4
    if let version = pendingRotations[url]?.version ?? displayedVersion {
      pendingRotations[url] = turns == 0 ? nil : PendingRotation(turns: turns, version: version)
    }
    canvas.angle = turns
    canvas.reset()
    if autoSaveRotation { saveRotation() }
  }

  private func runKeyboardConfirmation(_ alert: NSAlert) -> NSApplication.ModalResponse {
    let dialog = alert.window
    let choices = alert.buttons
    dialog.initialFirstResponder = choices[0]
    var selected = 0

    // Keep the selection visible even when macOS keyboard navigation is disabled.
    let ring = NSView()
    ring.wantsLayer = true
    ring.layer?.borderColor = NSColor.keyboardFocusIndicatorColor.cgColor
    ring.layer?.borderWidth = 3
    func focus(_ index: Int) {
      selected = (index + choices.count) % choices.count
      let button = choices[selected]
      dialog.makeFirstResponder(button)
      ring.removeFromSuperview()
      ring.frame = button.frame.insetBy(dx: -3, dy: -3)
      ring.layer?.cornerRadius = ring.frame.height / 2
      button.superview?.addSubview(ring, positioned: .below, relativeTo: button)
    }

    let observer = NotificationCenter.default.addObserver(
      forName: NSWindow.didBecomeKeyNotification, object: dialog, queue: .main
    ) { _ in
      dialog.contentView?.layoutSubtreeIfNeeded()
      focus(selected)
    }
    let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard NSApp.modalWindow === dialog, dialog.isKeyWindow,
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty
      else { return event }
      switch event.keyCode {
      case 123: focus(selected - 1)
      case 124: focus(selected + 1)
      case 126: focus(selected - 1)
      case 125: focus(selected + 1)
      case 48: focus(selected + (event.modifierFlags.contains(.shift) ? -1 : 1))
      case 49, 36, 76, 53:
        guard !event.isARepeat else { return nil }
        let target = event.keyCode == 49 ? selected : (event.keyCode == 53 ? choices.count - 1 : 0)
        choices[target].performClick(nil)
      default: return event
      }
      return nil
    }
    defer {
      if let monitor { NSEvent.removeMonitor(monitor) }
      NotificationCenter.default.removeObserver(observer)
      ring.removeFromSuperview()
    }
    return alert.runModal()
  }

  private func saveRotation() {
    guard !saving, let url = current, let rotation = pendingRotations[url] else { return }
    var skipAfterSuccess = false
    saving = true
    update()
    if !autoSaveRotation && !skipRotationConfirmation {
      let alert = NSAlert()
      alert.messageText = t("是否修改？", "Save changes?")
      alert.informativeText = t("保存旋转并覆盖原文件。", "Save the rotation and replace the original file.")
      alert.addButton(withTitle: t("确认", "Confirm")).keyEquivalent = "\r"
      alert.addButton(withTitle: t("应用退出前不再提示", "Don’t Ask Again Until Quit")).keyEquivalent = ""
      alert.addButton(withTitle: t("取消", "Cancel")).keyEquivalent = "\u{1b}"
      if pinned { alert.window.level = window.level }
      let choice = runKeyboardConfirmation(alert)
      guard choice == .alertFirstButtonReturn || choice == .alertSecondButtonReturn else {
        saving = false
        update()
        return
      }
      skipAfterSuccess = choice == .alertSecondButtonReturn
    }
    let rememberChoice = skipAfterSuccess
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try rotation.write(to: url) }
      DispatchQueue.main.async {
        self.saving = false
        switch result {
        case .success:
          self.pendingRotations.removeValue(forKey: url)
          if rememberChoice { self.skipRotationConfirmation = true }
          self.cache.removeObject(forKey: url as NSURL)
          if self.current == url { self.show() } else { self.update() }
        case .failure(let error):
          self.update()
          let alert = NSAlert(error: error)
          if self.pinned { alert.window.level = self.window.level }
          alert.runModal()
        }
      }
    }
  }

  private var reviewing = false

  private func writeBatch(_ batch: RotationBatch) -> [URL: String] {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 86),
                        styleMask: [.titled], backing: .buffered, defer: false)
    panel.title = t("正在保存旋转", "Saving rotations")
    panel.level = window.level
    panel.center()
    let label = NSTextField(labelWithString: "")
    label.frame = NSRect(x: 20, y: 45, width: 380, height: 22)
    label.lineBreakMode = .byTruncatingMiddle
    let progress = NSProgressIndicator(frame: NSRect(x: 20, y: 18, width: 380, height: 18))
    progress.isIndeterminate = false
    progress.maxValue = Double(batch.entries.count)
    panel.contentView?.addSubview(label)
    panel.contentView?.addSubview(progress)
    var outcome: [URL: String]?
    saving = true
    update()
    DispatchQueue.global(qos: .userInitiated).async {
      let errors = batch.write { index, url in
        DispatchQueue.main.async {
          label.stringValue = "\(index + 1) / \(batch.entries.count)   \(url.lastPathComponent)"
          progress.doubleValue = Double(index)
        }
      }
      DispatchQueue.main.async {
        outcome = errors
        progress.doubleValue = progress.maxValue
        NSApp.stopModal()
      }
    }
    defer {
      panel.orderOut(nil)
      saving = false
    }
    while true {
      NSApp.runModal(for: panel)
      if let outcome { return outcome }
    }
  }

  private func maySwitch(to next: URL) -> Bool {
    guard !reviewing else { return false }
    guard let current, current != next, !autoSaveRotation,
      UserDefaults.standard.bool(forKey: "askBeforeSwitching"),
      pendingRotations[current] != nil else { return true }
    return reviewRotations(only: current)
  }

  private func reviewRotations(only url: URL? = nil) -> Bool {
    guard !saving, !reviewing else { return false }
    var edits = pendingRotations.filter { url == nil || $0.key == url }
    guard !edits.isEmpty else { return true }
    reviewing = true
    defer { reviewing = false }
    var failures = [URL: String]()
    while !edits.isEmpty {
      let batch = RotationBatch(edits)
      let review = RotationReview(batch: batch, failures: failures, leavingImage: url != nil)
      if pinned { review.alert.window.level = window.level }
      let choice = runKeyboardConfirmation(review.alert)
      if let selected = review.selected {
        openImage(selected)
        window.makeKeyAndOrderFront(nil)
        return false
      }
      switch choice {
      case .alertFirstButtonReturn:
        failures = writeBatch(batch)
        for entry in batch.entries where failures[entry.key] == nil {
          pendingRotations.removeValue(forKey: entry.key)
          cache.removeObject(forKey: entry.key as NSURL)
          edits.removeValue(forKey: entry.key)
        }
        if !failures.isEmpty {
          if let current, pendingRotations[current] == nil { show() }
          else { update() }
        }
      case .alertSecondButtonReturn:
        for key in edits.keys { pendingRotations.removeValue(forKey: key) }
        return true
      default: return false
      }
    }
    return true
  }

  var scanID = 0
  var ready = false
  var pending: URL?
  private lazy var preferences = makeSettingsWindow()
  private var dimensions = ""

  private var looping = UserDefaults.standard.object(forKey: "loopImages") as? Bool ?? true
  private let notice = NSTextField(labelWithString: "")
  private var noticeTimer: Timer?
  private var promptedDirection: Int?
  private var pinned = false

  @objc private func showSettings() {
    preferences.level = window.level
    preferences.makeKeyAndOrderFront(nil)
  }

  private func clearNotice() {
    noticeTimer?.invalidate()
    noticeTimer = nil
    promptedDirection = nil
    notice.isHidden = true
    notice.superview?.isHidden = true
  }

  private func prompt(_ direction: Int) {
    clearNotice()
    promptedDirection = direction
    notice.stringValue = direction > 0
      ? t("已到最后一张 · 再按下一张回到开头", "Last image · Press Next again to return to the first")
      : t("已到第一张 · 再按上一张跳到末尾", "First image · Press Previous again to go to the last")
    displayNotice(for: 1.2)
  }

  private func copyCurrentImage(asFile: Bool) {
    guard let url = current else { return }
    let pasteboard = NSPasteboard.general
    let copied: Bool
    if asFile && !FileManager.default.fileExists(atPath: url.path) {
      copied = false
    } else {
      pasteboard.clearContents()
      copied = asFile ? pasteboard.writeObjects([url as NSURL]) :
        pasteboard.setString(url.path, forType: .string)
    }
    noticeTimer?.invalidate()
    if copied {
      notice.stringValue = asFile ? t("文件已复制到剪贴板", "File copied to clipboard") :
        t("路径已复制", "Path copied")
    } else {
      notice.stringValue = t("复制失败", "Copy failed")
    }
    displayNotice(for: 1)
  }

  private static let copyFileTag = 21

  private func imageContextMenu() -> NSMenu? {
    guard current != nil else { return nil }
    let menu = NSMenu()
    menu.autoenablesItems = false
    let items = [
      (Self.copyFileTag, t("复制文件", "Copy File")),
      (14, t("复制路径", "Copy Path")),
      (22, inspector.isHidden ? t("查看图片元数据", "Show Image Metadata") : t("隐藏图片元数据", "Hide Image Metadata")),
      (8, t("重命名…", "Rename…")),
      (9, t("移到废纸篓…", "Move to Trash…")),
      (11, t("设置…", "Settings…")),
    ]
    for (tag, title) in items {
      if [22, 8, 11].contains(tag) { menu.addItem(.separator()) }
      let item = menu.addItem(withTitle: title, action: #selector(handleImageMenu(_:)), keyEquivalent: "")
      item.tag = tag
      item.target = self
      bind(item, tag)
      item.isEnabled = tag == 22 || buttons.first(where: { $0.tag == tag })?.isEnabled == true
    }
    return menu
  }

  @objc private func handleImageMenu(_ item: NSMenuItem) { act(item.tag) }

  private func displayNotice(for duration: Double) {
    notice.isHidden = false
    notice.superview?.isHidden = false
    let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
      self?.notice.isHidden = true
      self?.notice.superview?.isHidden = true
    }
    noticeTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func navigate(_ direction: Int, repeating: Bool) {
    switch Navigation.step(index: index, count: files.count, direction: direction,
                           looping: looping, prompted: promptedDirection == direction,
                           visible: !notice.isHidden, repeating: repeating) {
    case .stay: return
    case .prompt: prompt(direction)
    case .move(let next):
      guard maySwitch(to: files[next]) else { return }
      index = next
      show()
      if looping && (index + direction < 0 || index + direction >= files.count) {
        prompt(direction)
      }
    }
  }

  private var showingChinese = chinese
  private var scheme = UserDefaults.standard.string(forKey: "viewerScheme") ?? "system"

  private func applyScheme() {
    switch scheme {
    case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
    case "light": NSApp.appearance = NSAppearance(named: .aqua)
    default: NSApp.appearance = nil
    }
    canvas.needsDisplay = true
  }

  private func bind(_ item: NSMenuItem, _ tag: Int) {
    let binding = ShortcutStore.shared.bindings[tag]?.first
    item.keyEquivalent = binding?.key ?? ""
    item.keyEquivalentModifierMask = binding?.flags ?? []
  }

  private func configureMenu() {
    let main = NSMenu()
    let menu = NSMenu()
    main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = menu
    let settings = menu.addItem(withTitle: t("设置…", "Settings…"), action: #selector(showSettings),
                 keyEquivalent: "")
    settings.target = self
    bind(settings, 11)
    menu.addItem(.separator())
    bind(menu.addItem(
      withTitle: t("退出 ", "Quit ") + Edition.current.name,
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""), 20)
    bind(menu.addItem(withTitle: t("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: ""), 19)
    let edit = NSMenu(title: t("编辑", "Edit"))
    main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
    for (name, key, sel) in [
      (t("全选", "Select All"), "a", "selectAll:"), (t("复制", "Copy"), "c", "copy:"),
      (t("粘贴", "Paste"), "v", "paste:"), (t("剪切", "Cut"), "x", "cut:"),
    ] {
      edit.addItem(withTitle: name, action: NSSelectorFromString(sel), keyEquivalent: key)
    }
    NSApp.mainMenu = main
  }

  private static func capsule(previous: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 44, height: 24), flipped: false) { bounds in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      context.saveGState()
      defer { context.restoreGState() }
      if !previous {
        context.translateBy(x: 44, y: 24)
        context.rotate(by: .pi)
      }
      context.setBlendMode(.clear)
      context.setLineWidth(2.3)
      context.setLineCap(.round)
      context.setLineJoin(.round)
      context.addLines(between: [CGPoint(x: 15, y: 17), CGPoint(x: 10, y: 12), CGPoint(x: 15, y: 7)])
      context.addLines(between: [CGPoint(x: 24, y: 10), CGPoint(x: 29, y: 15), CGPoint(x: 34, y: 10)])
      context.strokePath()
      return true
    }
    image.isTemplate = true
    return image
  }

  private func refreshNavigation() {
    let mode = ShortcutStore.shared.mode
    for tag in [5, 6] {
      let previous = tag == 5
      let button = buttons[tag]
      button.imagePosition = .imageOnly
      if mode == .both {
        button.symbolConfiguration = nil
        button.image = Self.capsule(previous: previous)
      } else {
        let axis = mode == .horizontal ? (previous ? "left" : "right") : (previous ? "up" : "down")
        button.image = NSImage(systemSymbolName: "chevron." + axis + ".circle.fill", accessibilityDescription: nil)
        button.symbolConfiguration = .init(pointSize: 24, weight: .medium)
      }
    }
    layoutInspector()
  }

  private static let floppyIcon: NSImage = {
    let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.setStroke()
      let path = NSBezierPath()
      path.lineWidth = 1.6
      path.lineJoinStyle = .round
      path.move(to: NSPoint(x: 2, y: 2))
      for point in [NSPoint(x: 16, y: 2), NSPoint(x: 16, y: 13),
                    NSPoint(x: 13, y: 16), NSPoint(x: 2, y: 16)] {
        path.line(to: point)
      }
      path.close()
      path.appendRect(NSRect(x: 5, y: 11, width: 7, height: 5))
      path.appendRect(NSRect(x: 5, y: 2, width: 8, height: 6))
      path.move(to: NSPoint(x: 10, y: 11))
      path.line(to: NSPoint(x: 10, y: 16))
      path.stroke()
      return true
    }
    icon.isTemplate = true
    return icon
  }()

  private var buttonTips: [String] {
    var labels = ViewerShortcut.labels
    labels[2] = t("点击恢复至 100%", "Click to reset to 100%")
    if pinned { labels[10] = t("取消置顶", "Unpin") }
    for tag in labels.indices {
      let keys = ShortcutStore.shared.text(tag)
      if !keys.isEmpty { labels[tag] += "  " + keys }
    }
    return labels
  }

  private var openHint: String {
    let key = ShortcutStore.shared.text(0)
    return key.isEmpty ? t("拖入图片", "Drop an image") :
      t("拖入图片，或按 \(key) 打开", "Drop an image or press \(key)")
  }

  private func refreshLanguage() {
    configureMenu()
    preferences.title = t("设置", "Settings")
    let tips = buttonTips
    refreshNavigation()
    renderInspector()
    for button in buttons + sideArrows + [infoButton] {
      button.toolTip = tips[button.tag]
      button.setAccessibilityLabel(tips[button.tag])
    }
    update()
    if current == nil {
      canvas.message = openHint
    } else if !canvas.hasImage {
      let loading = ["加载中…", "Loading…"].contains(canvas.message)
      canvas.message = loading ? t("加载中…", "Loading…") : t("无法显示此图片", "Cannot display image")
    }
    if !window.subtitle.isEmpty { window.subtitle = t("无法读取所在文件夹", "Folder unavailable") }
    if let direction = promptedDirection, !notice.isHidden { prompt(direction) }
    canvas.needsDisplay = true
  }

  @objc private func defaultsChanged(_ note: Notification) {
    canvas.rememberZoom = UserDefaults.standard.object(forKey: "rememberZoom") as? Bool ?? true
    if ready { updateBlankNavigation() }
    let newScheme = UserDefaults.standard.string(forKey: "viewerScheme") ?? "system"
    if newScheme != scheme {
      scheme = newScheme
      applyScheme()
    }
    if ready && showingChinese != chinese {
      showingChinese = chinese
      refreshLanguage()
    }
    refreshResolution()
    let value = UserDefaults.standard.object(forKey: "loopImages") as? Bool ?? true
    if value != looping {
      looping = value
      clearNotice()
      if ready { update() }
    }
  }
  @objc private func refreshResolution() {
    titleContainer?.dimensions = UserDefaults.standard.bool(forKey: "hideResolution") ? "" : dimensions
    resizeTitle()
  }

  private func resizeTitle() {
    guard let titleContainer else { return }
    let controls = window.standardWindowButton(.zoomButton)
    let measuredStart = controls.map { $0.convert($0.bounds, to: nil).maxX + 12 } ?? 80
    let left = max(measuredStart, titleContainer.convert(titleContainer.bounds.origin, to: nil).x)
    let width = max(0, floor(window.frame.width - left - 12))
    if titleContainer.frame.width != width {
      titleContainer.setFrameSize(NSSize(width: width, height: titleContainer.frame.height))
    }
    titleContainer.needsLayout = true
  }

  func applicationDidFinishLaunching(_ note: Notification) {
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.minSize = NSSize(width: 520, height: 300)
    if let screen = NSScreen.main ?? window.screen {
      let size = WindowSizing.restored(defaultFrame: window.frame.size, minimum: window.minSize,
                                       available: screen.visibleFrame.size)
      window.setFrame(NSRect(origin: screen.visibleFrame.origin, size: size), display: false)
      window.center()
    }
    window.title = Edition.current.name
    window.titleVisibility = .hidden
    let titlebarHeight = window.frame.height - window.contentRect(forFrameRect: window.frame).height
    fileTitle.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    fileTitle.lineBreakMode = .byTruncatingMiddle
    let renameGesture = NSClickGestureRecognizer(target: self, action: #selector(renameFromTitle))
    renameGesture.numberOfClicksRequired = 2
    fileTitle.addGestureRecognizer(renameGesture)
    let titleAccessory = NSTitlebarAccessoryViewController()
    titleAccessory.layoutAttribute = .left
    let title = TitlebarLabelContainer(label: fileTitle, size: NSSize(width: window.frame.width - 100, height: titlebarHeight))
    titleContainer = title
    titleAccessory.view = title
    window.addTitlebarAccessoryViewController(titleAccessory)
    queue.maxConcurrentOperationCount = 2
    cache.totalCostLimit = 48 * 1024 * 1024
    applyScheme()
    configureMenu()
    refreshResolution()
    NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged(_:)),
      name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
    let root = window.contentView!
    inspector.sizingOptions = []
    inspectorWidth = inspector.widthAnchor.constraint(equalToConstant: 0)
    infoButton.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: ViewerShortcut.labels[22])
    infoButton.isBordered = false
    infoButton.tag = 22
    infoButton.toolTip = buttonTips[22]
    infoButton.target = self
    infoButton.action = #selector(click)
    infoButton.symbolConfiguration = .init(pointSize: 16, weight: .regular)
    for v in [canvas, bar, inspector, infoButton] as [NSView] {
      v.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(v)
    }
    NSLayoutConstraint.activate([
      canvas.topAnchor.constraint(equalTo: root.topAnchor),
      canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      canvas.trailingAnchor.constraint(equalTo: inspector.leadingAnchor),
      inspectorWidth,
      inspector.topAnchor.constraint(equalTo: canvas.topAnchor),
      inspector.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),
      inspector.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      infoButton.widthAnchor.constraint(equalToConstant: 28),
      infoButton.heightAnchor.constraint(equalToConstant: 28),
      infoButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
      infoButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
      canvas.bottomAnchor.constraint(equalTo: bar.topAnchor),
      bar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      bar.heightAnchor.constraint(equalToConstant: 52),
      bar.centerXAnchor.constraint(equalTo: root.centerXAnchor),
    ])
    for (tag, symbol, label) in [
      (5, "chevron.left", t("上一张", "Previous Image")),
      (6, "chevron.right", t("下一张", "Next Image")),
      (5, "chevron.up", t("上一张", "Previous Image")),
      (6, "chevron.down", t("下一张", "Next Image")),
    ] {
      let arrow = NSButton(title: "", target: self, action: #selector(click))
      arrow.tag = tag
      arrow.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
      arrow.imagePosition = .imageOnly
      arrow.symbolConfiguration = .init(pointSize: 19, weight: .semibold)
      arrow.contentTintColor = .white
      arrow.toolTip = buttonTips[tag]
      arrow.setAccessibilityLabel(label)
      arrow.isBordered = false
      arrow.wantsLayer = true
      arrow.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
      arrow.layer?.cornerRadius = 22
      arrow.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(arrow)
      NSLayoutConstraint.activate([
        arrow.widthAnchor.constraint(equalToConstant: 44),
        arrow.heightAnchor.constraint(equalToConstant: 44),
      ])
      let vertical = symbol == "chevron.up" || symbol == "chevron.down"
      if vertical {
        arrow.centerXAnchor.constraint(equalTo: canvas.centerXAnchor).isActive = true
        (tag == 5 ? arrow.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 16)
                  : arrow.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -16)).isActive = true
      } else {
        arrow.centerYAnchor.constraint(equalTo: canvas.centerYAnchor).isActive = true
        (tag == 5 ? arrow.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 16)
                  : arrow.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -16)).isActive = true
      }
      sideArrows.append(arrow)
    }
    notice.isHidden = true
    notice.superview?.isHidden = true
    notice.translatesAutoresizingMaskIntoConstraints = false
    notice.textColor = .white
    notice.font = .systemFont(ofSize: 13, weight: .medium)
    let bubble = NSView()
    bubble.translatesAutoresizingMaskIntoConstraints = false
    bubble.wantsLayer = true
    bubble.isHidden = true
    bubble.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
    bubble.layer?.cornerRadius = 10
    bubble.layer?.masksToBounds = true
    notice.alignment = .center
    root.addSubview(bubble)
    bubble.addSubview(notice)
    NSLayoutConstraint.activate([
      notice.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
      notice.centerYAnchor.constraint(equalTo: canvas.centerYAnchor),
      bubble.leadingAnchor.constraint(equalTo: notice.leadingAnchor, constant: -16),
      bubble.trailingAnchor.constraint(equalTo: notice.trailingAnchor, constant: 16),
      bubble.topAnchor.constraint(equalTo: notice.topAnchor, constant: -9),
      bubble.bottomAnchor.constraint(equalTo: notice.bottomAnchor, constant: 9)
    ])
    bar.spacing = 3
    let icons = [
      "folder", "minus.magnifyingglass", "", "plus.magnifyingglass",
      "arrow.up.left.and.arrow.down.right", "chevron.left.circle.fill", "chevron.right.circle.fill",
      "rotate.right", "pencil", "trash", "pin", "gearshape", "", "rotate.left", "link", "doc.on.doc",
    ]
    let tips = buttonTips
    for (i, s) in icons.enumerated() {
      let b = i == 2 ? zoomPercentage : NSButton(frame: .zero)
      b.title = ""
      b.target = self
      b.action = #selector(click)
      let tag = i == icons.count - 1 ? Self.copyFileTag : i
      b.tag = tag
      b.toolTip = tips[tag]
      b.setAccessibilityLabel(ViewerShortcut.labels[tag])
      b.isBordered = false
      if i == 12 { b.image = Self.floppyIcon }
      if !s.isEmpty { b.image = NSImage(systemSymbolName: s, accessibilityDescription: tips[tag]) }
      if [5, 6].contains(i) {
        b.symbolConfiguration = .init(pointSize: 24, weight: .medium)
        b.contentTintColor = .systemGreen
      }
      let width = b.widthAnchor.constraint(equalToConstant: i == 2 ? 56 : 28)
      width.isActive = true
      if i != 2 { toolWidths.append(width) }
      buttons.append(b)
      if i == 12 { bar.insertArrangedSubview(b, at: 8) }
      else if i == 13 { bar.insertArrangedSubview(b, at: 7) }
      else if tag == Self.copyFileTag { bar.insertArrangedSubview(b, at: bar.arrangedSubviews.count - 1) }
      else { bar.addArrangedSubview(b) }
      if [4, 6, 9].contains(i) { bar.setCustomSpacing(8, after: b) }
    }
    canvas.rememberZoom = UserDefaults.standard.object(forKey: "rememberZoom") as? Bool ?? true
    canvas.wantsLayer = true
    canvas.layer?.masksToBounds = true
    canvas.onHover = { [weak self] edge in
      guard let self else { return }
      for (index, arrow) in self.sideArrows.enumerated() {
        let active = index == edge?.rawValue
        arrow.layer?.backgroundColor = (active ? NSColor.systemGreen : NSColor.black)
          .withAlphaComponent(active ? 0.85 : 0.6).cgColor
      }
    }
    canvas.onNavigate = { [weak self] edge in
      guard let self else { return }
      if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        let press = CAKeyframeAnimation(keyPath: "transform.scale")
        press.values = [1, 0.88, 1]
        press.duration = 0.18
        self.sideArrows[edge.rawValue].layer?.add(press, forKey: "press")
      }
      self.navigate(edge.step, repeating: false)
    }
    canvas.changed = { [weak self] in self?.update() }
    canvas.message = openHint
    canvas.registerForDraggedTypes([.fileURL])
    canvas.contextMenu = { [weak self] in self?.imageContextMenu() }
    canvas.dropped = { [weak self] in self?.load($0) }
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, NSApp.modalWindow == nil else { return e }
      let store = ShortcutStore.shared
      if let tag = store.recording, self.preferences.isKeyWindow {
        if !e.isARepeat, let key = ShortcutKey(e) { store.assign(key, to: tag) }
        return nil
      }
      guard self.window.isKeyWindow else { return e }
      if let text = self.window.firstResponder as? NSTextView, text.isDescendant(of: self.inspector),
         ShortcutKey(e) == ShortcutKey("c", .command), text.selectedRange().length > 0 {
        text.copy(nil)
        return nil
      }
      guard (self.window.firstResponder as? NSTextView)?.isEditable != true,
            let key = ShortcutKey(e), let tag = store.action(for: key) else { return e }
      if e.isARepeat && ![1, 3, 5, 6].contains(tag) { return nil }
      switch tag {
      case 5, 6: self.navigate(tag == 5 ? -1 : 1, repeating: e.isARepeat)
      case 15, 16:
        if !self.files.isEmpty {
          let next = tag == 15 ? 0 : self.files.count - 1
          guard self.maySwitch(to: self.files[next]) else { return nil }
          self.index = next
          self.show()
        }
      case 17: self.playback?.toggle()
      case 18:
        if self.window.styleMask.contains(.fullScreen) { self.window.toggleFullScreen(nil) }
      case 19: self.window.performClose(nil)
      case 20: NSApp.terminate(nil)
      default: self.act(tag)
      }
      return nil
    }
    ShortcutStore.shared.changed = { [weak self] in self?.refreshLanguage() }
    refreshNavigation()
    setInspector(UserDefaults.standard.bool(forKey: "showInspector"))
    ready = true
    update()
    if let pending { load(pending) }
    window.makeKeyAndOrderFront(nil)
    resizeTitle()
    NSApp.activate(ignoringOtherApps: true)
  }
  func application(_ app: NSApplication, open urls: [URL]) {
    guard let u = urls.first else { return }
    if ready {
      guard !reviewing else { return }
      load(u)
      window.makeKeyAndOrderFront(nil)
    } else {
      pending = u
    }
  }
  func windowDidResize(_ notification: Notification) { layoutInspector(); resizeTitle() }
  func windowDidEnterFullScreen(_ notification: Notification) { layoutInspector(); resizeTitle() }
  func windowDidExitFullScreen(_ notification: Notification) { layoutInspector(); resizeTitle() }

  func windowDidEndLiveResize(_ notification: Notification) {
    guard !window.styleMask.contains(.fullScreen) else { return }
    WindowSizing.save(window.frame.size)
  }

  func windowDidChangeScreen(_ notification: Notification) {
    guard ready, !window.styleMask.contains(.fullScreen), let screen = window.screen else { return }
    let visible = screen.visibleFrame
    let frame = window.frame
    guard frame.width > visible.width || frame.height > visible.height else { return }
    let size = CGSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
    let origin = CGPoint(x: max(visible.minX, min(frame.minX, visible.maxX - size.width)),
                         y: max(visible.minY, min(frame.minY, visible.maxY - size.height)))
    window.setFrame(NSRect(origin: origin, size: size), display: true)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool { reviewRotations() }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    reviewRotations() ? .terminateNow : .terminateCancel
  }

  func windowWillClose(_ n: Notification) {
    if !UserDefaults.standard.bool(forKey: "skipReveal"), let current { NSWorkspace.shared.activateFileViewerSelecting([current]) }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  private func updateBlankNavigation() {
    var edges = Set<Canvas.Edge>()
    if UserDefaults.standard.bool(forKey: "blankNavigation") {
      for (index, arrow) in sideArrows.enumerated() where !arrow.isHidden && arrow.isEnabled {
        if let edge = Canvas.Edge(rawValue: index) { edges.insert(edge) }
      }
    }
    canvas.availableEdges = edges
  }

  func update() {
    for b in buttons where b !== zoomPercentage { b.isEnabled = b.tag == 0 || b.tag >= 10 || current != nil }
    buttons[5].isEnabled = index > 0 || (looping && files.count > 1)
    buttons[6].isEnabled = index + 1 < files.count || (looping && files.count > 1)
    buttons[7].isEnabled = canvas.hasImage && !saving && !loadingImage
    buttons[13].isEnabled = buttons[7].isEnabled
    buttons[14].isEnabled = current != nil
    buttons.last?.isEnabled = current != nil
    buttons[8].isEnabled = current != nil && !saving
    buttons[9].isEnabled = current != nil && !saving
    let dirty = current.flatMap { pendingRotations[$0] } != nil
    let save = buttons[12]
    save.isEnabled = dirty && !saving
    save.contentTintColor = save.isEnabled ? .systemGreen : .secondaryLabelColor
    if let url = current, RotationSupport(url.pathExtension) == .unavailable {
      let ext = url.pathExtension.uppercased()
      save.toolTip = t("\(ext) 仅支持临时旋转", "Temporary rotation only for \(ext).")
    } else if current != nil && displayedVersion == nil {
      save.toolTip = t("仅可保存可读取的单帧或单页图片", "Saving requires a readable single-frame or single-page image.")
    } else {
      save.toolTip = buttonTips[12]
    }
    let mode = ShortcutStore.shared.mode
    for (index, arrow) in sideArrows.enumerated() {
      let axis: NavigationMode = index < 2 ? .horizontal : .vertical
      arrow.isHidden = files.count < 2 || (mode != .both && mode != axis)
      arrow.isEnabled = buttons[arrow.tag].isEnabled
      arrow.alphaValue = arrow.isEnabled ? 1 : 0.38
    }
    updateBlankNavigation()
    zoomPercentage.display(canvas.hasImage ? canvas.scale : nil)
    if let current {
      window.title = "\(current.lastPathComponent)    ·    \(index+1) / \(files.count)"
      fileTitle.toolTip = (current.path as NSString).abbreviatingWithTildeInPath
    } else {
      window.title = Edition.current.name
      fileTitle.toolTip = nil
    }
    let name = current?.lastPathComponent ?? window.title
    let title = NSMutableAttributedString(string: dirty ? "●  " + name : name,
      attributes: [.font: fileTitle.font ?? NSFont.systemFont(ofSize: 13)])
    if dirty {
      title.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: NSRange(location: 0, length: 1))
    }
    fileTitle.attributedStringValue = title
    titleContainer?.position = current == nil ? "" : "·  \(index+1) / \(files.count)"
    titleContainer?.needsLayout = true
  }
  func load(_ u: URL) {
    guard maySwitch(to: u) else { return }
    openImage(u)
  }

  private func openImage(_ u: URL) {
    scanID += 1
    let id = scanID
    files = [u]
    index = 0
    cache.removeAllObjects()
    show()
    DispatchQueue.global(qos: .userInitiated).async {
      let result = try? list(u)
      DispatchQueue.main.async {
        guard self.scanID == id else { return }
        if let result,
          let i = result.firstIndex(where: {
            $0.standardizedFileURL == u.standardizedFileURL
              || $0.lastPathComponent == u.lastPathComponent
          })
        {
          self.files = result
          self.index = i
          self.update()
          self.preload()
        } else if result == nil {
          self.window.subtitle = t("无法读取所在文件夹", "Folder unavailable")
        }
      }
    }
  }
  func preload() {
    for i in [index - 1, index + 1] where files.indices.contains(i) {
      let u = files[i]
      let id = generation
      if u.pathExtension.lowercased() == "svg" { continue }
      if cache.object(forKey: u as NSURL) != nil { continue }
      queue.addOperation {
        guard let b = decode(u, limit: 1600) else { return }
        DispatchQueue.main.async {
          if id == self.generation {
            self.cache.setObject(
              NSImage(cgImage: b, size: .zero), forKey: u as NSURL, cost: b.bytesPerRow * b.height)
          }
        }
      }
    }
  }
  func show() {
    playback = nil
    clearNotice()
    guard let u = current else { return }
    generation += 1
    queue.cancelAllOperations()
    let id = generation
    window.subtitle = ""
    dimensions = ""
    reloadInspector()
    refreshResolution()
    loadingImage = true
    displayedVersion = nil
    canvas.angle = pendingRotations[u]?.turns ?? 0
    canvas.vector = nil
    canvas.bitmap = cache.object(forKey: u as NSURL)?.cgImage(
      forProposedRect: nil, context: nil, hints: nil)
    canvas.message = t("加载中…", "Loading…")
    canvas.beginLoading(u)
    queue.addOperation {
      let version = PendingRotation.supports(u) ? try? ImageFileVersion(u) : nil
      let animation = GIFPlayback(u)
      var pixels = ""
      let isSVG = u.pathExtension.lowercased() == "svg"
      let vector = isSVG ? loadSVG(u) : nil
      let b = isSVG ? nil : decode(u, limit: 16384) { pixels = $0 }
      if let size = vector?.size {
        pixels = String(format: "%.0f × %.0f", size.width, size.height)
      }
      let label = pixels
      DispatchQueue.main.async {
        guard self.generation == id else { return }
        self.dimensions = b == nil && vector == nil ? "" : label
        self.renderInspector()
        self.canvas.vector = vector
        self.refreshResolution()
        self.loadingImage = false
        self.displayedVersion = version
        self.canvas.bitmap = b
        if b != nil {
          self.playback = animation
          animation?.start(on: self.canvas)
        }
        self.canvas.message = t("无法显示此图片", "Cannot display image")
        self.canvas.finishLoading()
      }
    }
    preload()
  }
  @objc func click(_ b: NSButton) { act(b.tag) }
  func act(_ n: Int) {
    if n == 22 {
      let visible = inspector.isHidden
      setInspector(visible)
      UserDefaults.standard.set(visible, forKey: "showInspector")
      return
    }
    if n == Self.copyFileTag {
      copyCurrentImage(asFile: true)
      return
    }
    guard buttons.indices.contains(n), buttons[n].isEnabled else { return }
    switch n {
    case 0:
      let p = NSOpenPanel()
      p.allowedContentTypes = [.image] + PictureFormat.types
      if pinned { p.level = window.level }
      if p.runModal() == .OK, let url = p.url { load(url) }
    case 1: canvas.adjust(0.8)
    case 2: canvas.reset(1)
    case 3: canvas.adjust(1.25)
    case 4: canvas.reset()
    case 5, 6:
      navigate(n == 5 ? -1 : 1, repeating: false)
    case 10:
      pinned.toggle()
      window.level = pinned ? NSWindow.Level(rawValue: 25) : .normal
      if preferences.isVisible { preferences.level = window.level; preferences.orderFront(nil) }
      let tip = pinned ? t("取消置顶", "Unpin") : t("窗口置顶", "Keep on Top")
      buttons[10].toolTip = buttonTips[10]
      buttons[10].image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: tip)
      buttons[10].contentTintColor = pinned ? .systemGreen : nil
    case 11: showSettings()
    case 7, 13: rotateCurrentImage(clockwise: n == 7)
    case 12: saveRotation()
    case 14: copyCurrentImage(asFile: false)
    default:
      guard let u = current else { return }
      let a = NSAlert()
      let rename = n == 8
      a.messageText = rename ? t("重命名", "Rename") : t("移到废纸篓？", "Move to Trash?")
      a.informativeText = u.lastPathComponent
      let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
      field.stringValue = u.deletingPathExtension().lastPathComponent
      if rename {
        a.accessoryView = field
        a.window.initialFirstResponder = field
      }
      a.addButton(withTitle: rename ? t("重命名", "Rename") : t("移到废纸篓", "Move to Trash"))
      a.addButton(withTitle: t("取消", "Cancel")).keyEquivalent = "\u{1b}"
      if pinned { a.window.level = window.level }
      let choice = rename ? a.runModal() : runKeyboardConfirmation(a)
      guard choice == .alertFirstButtonReturn, current == u else { return }
      do {
        if rename {
          let name = field.stringValue
          guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !name.contains("/"),
            !name.hasPrefix(".")
          else { throw CocoaError(.fileWriteInvalidFileName) }
          let dest = u.deletingLastPathComponent().appendingPathComponent(
            name + "." + u.pathExtension)
          if dest.path == u.path { return }
          try FileManager.default.moveItem(at: u, to: dest)
          canvas.moveViewport(from: u, to: dest)
          pendingRotations[dest] = pendingRotations.removeValue(forKey: u)
          openImage(dest)
        } else {
          try FileManager.default.trashItem(at: u, resultingItemURL: nil)
          canvas.moveViewport(from: u, to: nil)
          pendingRotations.removeValue(forKey: u)
          scanID += 1
          files.remove(at: index)
          if files.isEmpty {
            generation += 1
            playback = nil
            if pendingRotations.isEmpty { window.close() }
            else if reviewRotations() { window.close() }
            else if current == nil, let next = pendingRotations.keys.first { openImage(next) }
          } else {
            index = min(index, files.count - 1)
            show()
          }
        }
      } catch {
        let alert = NSAlert(error: error)
        if pinned { alert.window.level = window.level }
        alert.runModal()
      }
    }
  }
}
let app = NSApplication.shared
let viewer = Viewer()
app.setActivationPolicy(.regular)
app.delegate = viewer
app.run()
