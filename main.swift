import Cocoa

let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
func t(_ zh: String, _ en: String) -> String { chinese ? zh : en }
let formats = Set(
  "jpg jpeg png webp gif heic heif bmp tif tiff".split(separator: " ").map(String.init))
func list(_ url: URL) throws -> [URL] {
  try FileManager.default.contentsOfDirectory(
    at: url.deletingLastPathComponent(), includingPropertiesForKeys: [.isDirectoryKey],
    options: .skipsHiddenFiles
  )
  .filter { formats.contains($0.pathExtension.lowercased()) && !$0.hasDirectoryPath }
  .sorted {
    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
  }
}

class Viewer: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 940, height: 680),
    styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
  let canvas = Canvas()
  let bar = NSStackView()
  let cache = NSCache<NSURL, NSImage>()
  let queue = OperationQueue()
  var buttons = [NSButton]()
  private var sideArrows: [NSButton] = []
  var files = [URL]()
  var index = 0
  var current: URL? { files.indices.contains(index) ? files[index] : nil }
  var generation = 0
  var scanID = 0
  var ready = false
  var pending: URL?
  private lazy var preferences = makeSettingsWindow()
  private let resolution = NSTextField(labelWithString: "")
  private var dimensions = ""
  private let accessory = NSTitlebarAccessoryViewController()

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
    notice.isHidden = false
    notice.superview?.isHidden = false
    let timer = Timer(timeInterval: 1.2, repeats: false) { [weak self] _ in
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
      index = next
      show()
      if looping && (index + direction < 0 || index + direction >= files.count) {
        prompt(direction)
      }
    }
  }

  @objc private func defaultsChanged(_ note: Notification) {
    refreshResolution()
    let value = UserDefaults.standard.object(forKey: "loopImages") as? Bool ?? true
    if value != looping {
      looping = value
      clearNotice()
      if ready { update() }
    }
  }
  @objc private func refreshResolution() {
    resolution.stringValue = dimensions
    accessory.isHidden = dimensions.isEmpty || UserDefaults.standard.bool(forKey: "hideResolution")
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
    window.title = "Mori Viewer"
    queue.maxConcurrentOperationCount = 2
    cache.totalCostLimit = 48 * 1024 * 1024
    let main = NSMenu()
    let menu = NSMenu()
    main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = menu
    menu.addItem(withTitle: t("设置…", "Settings…"), action: #selector(showSettings),
                 keyEquivalent: ",").target = self
    menu.addItem(.separator())
    resolution.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    resolution.textColor = .secondaryLabelColor
    resolution.alignment = .right
    let holder = NSView(frame: NSRect(x: 0, y: 0, width: 132, height: 22))
    holder.addSubview(resolution)
    resolution.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      resolution.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
      resolution.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -12)
    ])
    accessory.layoutAttribute = .right
    accessory.view = holder
    window.addTitlebarAccessoryViewController(accessory)
    refreshResolution()
    NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged(_:)),
      name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
    menu.addItem(
      withTitle: t("退出 Mori Viewer", "Quit Mori Viewer"),
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    menu.addItem(withTitle: t("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = NSMenu(title: t("编辑", "Edit"))
    main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
    for (name, key, sel) in [
      (t("全选", "Select All"), "a", "selectAll:"), (t("复制", "Copy"), "c", "copy:"),
      (t("粘贴", "Paste"), "v", "paste:"), (t("剪切", "Cut"), "x", "cut:"),
    ] {
      edit.addItem(withTitle: name, action: NSSelectorFromString(sel), keyEquivalent: key)
    }
    NSApp.mainMenu = main
    let root = window.contentView!
    for v in [canvas, bar] as [NSView] {
      v.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(v)
    }
    NSLayoutConstraint.activate([
      canvas.topAnchor.constraint(equalTo: root.topAnchor),
      canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      canvas.bottomAnchor.constraint(equalTo: bar.topAnchor),
      bar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      bar.heightAnchor.constraint(equalToConstant: 52),
      bar.centerXAnchor.constraint(equalTo: root.centerXAnchor),
    ])
    for (tag, symbol, label) in [
      (5, "chevron.left", t("上一张", "Previous Image")),
      (6, "chevron.right", t("下一张", "Next Image")),
    ] {
      let arrow = NSButton(title: "", target: self, action: #selector(click))
      arrow.tag = tag
      arrow.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
      arrow.imagePosition = .imageOnly
      arrow.symbolConfiguration = .init(pointSize: 19, weight: .semibold)
      arrow.contentTintColor = .white
      arrow.toolTip = label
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
        arrow.centerYAnchor.constraint(equalTo: canvas.centerYAnchor),
        tag == 5
          ? arrow.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 16)
          : arrow.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -16),
      ])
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
    bar.spacing = 5
    let icons = [
      "folder", "minus.magnifyingglass", "", "plus.magnifyingglass",
      "arrow.up.left.and.arrow.down.right", "chevron.left.circle.fill", "chevron.right.circle.fill",
      "rotate.right", "pencil", "trash", "pin", "gearshape",
    ]
    let tips =
      chinese
      ? ["打开", "缩小", "原始尺寸", "放大", "适应窗口", "上一张", "下一张", "旋转", "重命名", "移到废纸篓", "窗口置顶", "设置"]
      : [
        "Open", "Zoom out", "Actual size", "Zoom in", "Fit", "Previous", "Next", "Rotate", "Rename",
        "Move to Trash", "Keep on Top", "Settings",
      ]
    for (i, s) in icons.enumerated() {
      let b = NSButton(title: s.isEmpty ? "100%" : "", target: self, action: #selector(click))
      b.tag = i
      b.toolTip = tips[i]
      b.isBordered = false
      if !s.isEmpty { b.image = NSImage(systemSymbolName: s, accessibilityDescription: tips[i]) }
      if [5, 6].contains(i) {
        b.symbolConfiguration = .init(pointSize: 24, weight: .medium)
        b.contentTintColor = .systemGreen
      }
      b.widthAnchor.constraint(equalToConstant: i == 2 ? 58 : 32).isActive = true
      buttons.append(b)
      bar.addArrangedSubview(b)
      if [4, 6, 9].contains(i) { bar.setCustomSpacing(12, after: b) }
    }
    canvas.changed = { [weak self] in self?.update() }
    canvas.message = t("拖入图片，或按 ⌘O 打开", "Drop an image or press ⌘O")
    canvas.registerForDraggedTypes([.fileURL])
    canvas.dropped = { [weak self] in self?.load($0) }
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, self.window.isKeyWindow, NSApp.modalWindow == nil else { return e }
      if e.modifierFlags.contains(.command) {
        switch e.charactersIgnoringModifiers {
        case "w": self.window.performClose(nil)
        case "o": self.act(0)
        case "0": self.act(4)
        case "1": self.act(2)
        case "r": self.act(7)
        default: if e.keyCode == 51 { self.act(9) } else { return e }
        }
      } else {
        switch e.keyCode {
        case 123: self.navigate(-1, repeating: e.isARepeat)
        case 124: self.navigate(1, repeating: e.isARepeat)
        case 36: self.act(8)
        case 53:
          if self.window.styleMask.contains(.fullScreen) {
            self.window.toggleFullScreen(nil)
          } else {
            self.window.performClose(nil)
          }
        case 24, 69: self.act(3)
        case 27, 78: self.act(1)
        case 115, 119:
          if !self.files.isEmpty {
            self.index = e.keyCode == 115 ? 0 : self.files.count - 1
            self.show()
          }
        default: return e
        }
      }
      return nil
    }
    ready = true
    update()
    if let pending { load(pending) }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func application(_ app: NSApplication, open urls: [URL]) {
    guard let u = urls.first else { return }
    if ready {
      load(u)
      window.makeKeyAndOrderFront(nil)
    } else {
      pending = u
    }
  }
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

  func windowWillClose(_ n: Notification) {
    if !UserDefaults.standard.bool(forKey: "skipReveal"), let current { NSWorkspace.shared.activateFileViewerSelecting([current]) }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func update() {
    for b in buttons { b.isEnabled = b.tag == 0 || b.tag >= 10 || current != nil }
    buttons[5].isEnabled = index > 0 || (looping && files.count > 1)
    buttons[6].isEnabled = index + 1 < files.count || (looping && files.count > 1)
    for arrow in sideArrows {
      arrow.isHidden = files.count < 2
      arrow.isEnabled = buttons[arrow.tag].isEnabled
      arrow.alphaValue = arrow.isEnabled ? 1 : 0.38
    }
    buttons[2].title = canvas.bitmap == nil ? "—" : String(format: "%.0f%%", canvas.scale * 100)
    if let current {
      window.title = "\(current.lastPathComponent)    ·    \(index+1) / \(files.count)"
    }
  }
  func load(_ u: URL) {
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
    clearNotice()
    guard let u = current else { return }
    generation += 1
    queue.cancelAllOperations()
    let id = generation
    window.subtitle = ""
    dimensions = ""
    refreshResolution()
    canvas.angle = 0
    canvas.bitmap = cache.object(forKey: u as NSURL)?.cgImage(
      forProposedRect: nil, context: nil, hints: nil)
    canvas.message = t("加载中…", "Loading…")
    canvas.reset()
    queue.addOperation {
      var pixels = ""
      let b = decode(u, limit: 16384) { pixels = $0 }
      let label = pixels
      DispatchQueue.main.async {
        guard self.generation == id else { return }
        self.dimensions = b == nil ? "" : label
        self.refreshResolution()
        self.canvas.bitmap = b
        self.canvas.message = t("无法显示此图片", "Cannot display image")
        self.canvas.refresh()
      }
    }
    preload()
  }
  @objc func click(_ b: NSButton) { act(b.tag) }
  func act(_ n: Int) {
    guard buttons[n].isEnabled else { return }
    switch n {
    case 0:
      let p = NSOpenPanel()
      p.allowedContentTypes = [.image]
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
      buttons[10].toolTip = tip
      buttons[10].image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: tip)
      buttons[10].contentTintColor = pinned ? .systemGreen : nil
    case 11: showSettings()
    case 7:
      canvas.angle += 1
      canvas.reset()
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
      guard a.runModal() == .alertFirstButtonReturn, current == u else { return }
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
          load(dest)
        } else {
          try FileManager.default.trashItem(at: u, resultingItemURL: nil)
          scanID += 1
          files.remove(at: index)
          if files.isEmpty {
            window.close()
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
