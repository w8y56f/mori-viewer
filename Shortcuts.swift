import SwiftUI

enum ViewerShortcut {
  static var labels: [String] {
    [
      t("打开图片", "Open image"), t("缩小", "Zoom out"), t("原始尺寸", "Actual size"),
      t("放大", "Zoom in"), t("适应窗口", "Fit to window"), t("上一张", "Previous image"),
      t("下一张", "Next image"), t("顺时针旋转", "Rotate clockwise"), t("重命名", "Rename"),
      t("移到废纸篓", "Move to Trash"), t("窗口置顶", "Keep on Top"), t("设置", "Settings"),
      t("保存旋转", "Save rotation"), t("逆时针旋转", "Rotate counterclockwise"),
      t("复制图片绝对路径", "Copy absolute image path"),
      t("第一张", "First image"), t("最后一张", "Last image"),
      t("暂停或继续播放 GIF", "Pause or resume GIF playback"),
      t("退出全屏", "Exit full screen"),
      t("关闭当前窗口", "Close window"), t("退出 ", "Quit ") + Edition.current.name, t("复制文件", "Copy file"),
      t("显示或隐藏图片信息", "Toggle image info"),
    ]
  }

}

struct ShortcutKey: Codable, Equatable {
  let key: String
  let modifiers: UInt

  init(_ key: String, _ flags: NSEvent.ModifierFlags = []) {
    self.key = key
    modifiers = flags.intersection([.control, .option, .shift, .command]).rawValue
  }

  init?(_ event: NSEvent) {
    let special: [UInt16: String] = [
      36: "\r", 49: " ", 51: "\u{8}", 53: "\u{1b}", 115: "\u{f729}", 119: "\u{f72b}",
      123: "\u{f702}", 124: "\u{f703}", 125: "\u{f701}", 126: "\u{f700}",
      69: "=", 78: "-"
    ]
    guard let value = special[event.keyCode] ?? event.characters(byApplyingModifiers: [])?.lowercased(),
          value.count == 1, value != "\t" else { return nil }
    self.init(value, event.modifierFlags)
  }

  var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }

  var display: String {
    let names = ["\r":"Return", " ":"Space", "\u{8}":"⌫", "\u{1b}":"Esc",
      "\u{f729}":"Home", "\u{f72b}":"End", "\u{f702}":"←", "\u{f703}":"→",
      "\u{f701}":"↓", "\u{f700}":"↑"]
    var text = ""
    if flags.contains(.control) { text += "⌃" }
    if flags.contains(.option) { text += "⌥" }
    if flags.contains(.shift) && key != "=" { text += "⇧" }
    if flags.contains(.command) { text += "⌘" }
    if key == "=" && flags.contains(.shift) { return text + "+" }
    if let code = key.unicodeScalars.first?.value, (0xf704...0xf726).contains(code) {
      return text + "F" + String(code - 0xf704 + 1)
    }
    return text + (names[key] ?? key.uppercased())
  }
}

enum NavigationMode: String, CaseIterable {
  case horizontal, vertical, both

  var title: String {
    switch self {
    case .horizontal: return t("左右方向键", "Left and right arrows")
    case .vertical: return t("上下方向键", "Up and down arrows")
    case .both: return t("左右及上下方向键", "All four arrow keys")
    }
  }

  func keys(previous: Bool) -> [ShortcutKey] {
    let horizontal = ShortcutKey(previous ? "\u{f702}" : "\u{f703}")
    let vertical = ShortcutKey(previous ? "\u{f700}" : "\u{f701}")
    switch self {
    case .horizontal: return [horizontal]
    case .vertical: return [vertical]
    case .both: return [horizontal, vertical]
    }
  }
}

final class ShortcutStore: ObservableObject {
  static let shared = ShortcutStore()
  static let order = [0, 5, 6, 15, 16, 3, 1, 2, 4, 7, 13, 12, 21, 14, 22, 17, 8, 9, 10, 11, 18, 19, 20]
  static let defaults: [Int: [ShortcutKey]] = [
    0: [.init("o", .command)], 1: [.init("-"), .init("-", .command)],
    2: [.init("0", .command)], 3: [.init("="), .init("=", .command), .init("=", [.command,.shift])],
    5: [.init("\u{f702}")], 6: [.init("\u{f703}")], 7: [.init("r", .command)],
    8: [.init("\r")], 9: [.init("\u{8}", .command)], 11: [.init(",", .command)],
    12: [.init("s", .command)], 13: [.init("r", [.command,.shift])],
    14: [.init("c", [.command,.option])], 15: [.init("\u{f729}")], 16: [.init("\u{f72b}")],
    17: [.init(" ")], 18: [.init("\u{1b}")], 19: [.init("w", .command)], 20: [.init("q", .command)],
    21: [.init("c", .command)], 22: [.init("i", .command)]
  ]
  private let storageKey = "viewerShortcuts.v1"
  @Published private(set) var mode = NavigationMode(rawValue:
    UserDefaults.standard.string(forKey: "navigationMode") ?? "") ?? .horizontal
  @Published private(set) var bindings = defaults
  @Published var recording: Int?
  var slot = 0
  @Published var error = ""
  var changed: (() -> Void)?

  init() {
    if let data = UserDefaults.standard.data(forKey: storageKey),
       let saved = try? JSONDecoder().decode([Int:[ShortcutKey]].self, from: data) {
      bindings.merge(saved) { _, custom in custom }
      if saved[22] == nil && saved.values.contains(where: { $0.contains(ShortcutKey("i", .command)) }) {
        bindings[22] = []
      }
      if saved[21] == nil && saved.values.contains(where: { $0.contains(ShortcutKey("c", .command)) }) {
        bindings[21] = []
      }
    }
  }

  func action(for key: ShortcutKey) -> Int? {
    bindings.first { $0.value.contains(key) }?.key
  }

  func text(_ tag: Int) -> String {
    (bindings[tag] ?? []).map(\.display).joined(separator: " / ")
  }

  func finish() {
    recording = nil
    error = ""
  }

  func assign(_ key: ShortcutKey?, to tag: Int) {
    if let key, let other = action(for: key), other != tag {
      error = t("已用于", "Already used by") + "「" + ViewerShortcut.labels[other] + "」"
      return
    }
    var keys = bindings[tag] ?? []
    if let key {
      if keys.indices.contains(slot) { keys[slot] = key }
      else { keys.append(key) }
    } else if keys.indices.contains(slot) { keys.remove(at: slot) }
    bindings[tag] = keys.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    persist()
  }

  func selectMode(_ selection: NavigationMode) -> String? {
    let arrows = NavigationMode.both.keys(previous: true) + NavigationMode.both.keys(previous: false)
    var updated = bindings
    for tag in [5, 6] {
      let required = selection.keys(previous: tag == 5)
      for key in required {
        if let other = action(for: key), other != 5 && other != 6 {
          return key.display + t(" 已用于「", " is assigned to “") + ViewerShortcut.labels[other]
            + t("」。请先在快捷键中更改该绑定。", "”. Change it in Shortcuts first.")
        }
      }
      updated[tag] = required + (bindings[tag] ?? []).filter { !arrows.contains($0) }
    }
    bindings = updated
    mode = selection
    persist()
    return nil
  }

  func reset() {
    mode = .horizontal
    bindings = Self.defaults
    persist()
  }

  private func persist() {
    finish()
    UserDefaults.standard.set(mode.rawValue, forKey: "navigationMode")
    UserDefaults.standard.set(try? JSONEncoder().encode(bindings), forKey: storageKey)
    changed?()
  }
}

struct ShortcutList: View {
  @State private var confirmingReset = false
  @ObservedObject private var store = ShortcutStore.shared

  var body: some View {
    VStack {
      ScrollView {
        VStack(spacing: 0) {
          ForEach(ShortcutStore.order, id: \.self) { tag in
            let keys = store.bindings[tag] ?? []
            HStack {
              Text(ViewerShortcut.labels[tag])
              Spacer()
              ForEach(0..<max(keys.count, 1, ShortcutStore.defaults[tag]?.count ?? 0), id: \.self) { index in
                let active = store.recording == tag && store.slot == index
                Button {
                  store.finish()
                  store.slot = index
                  store.recording = tag
                } label: {
                  Text(active ? t("请按快捷键…", "Press keys…") :
                    !keys.indices.contains(index) ? t("未设置", "Unassigned") : keys[index].display)
                    .monospaced().frame(minWidth: 70)
                }.tint(active ? Color.accentColor : nil)
                Button {
                  store.slot = index
                  store.assign(nil, to: tag)
                } label: {
                  Image(systemName: "xmark.circle")
                }.buttonStyle(.plain).disabled(!keys.indices.contains(index)).help(t("清除快捷键", "Clear shortcut"))
              }
            }.padding(.vertical, 5)
            Divider()
          }
        }.padding(.horizontal, 16)
      }
      HStack {
        if !store.error.isEmpty { Text(store.error).foregroundStyle(.red) }
        else { Text(t("点击快捷键后按下新的按键组合。", "Click a shortcut, then press a new key combination.")).font(.caption).foregroundStyle(.secondary) }
        Spacer()
        if store.recording != nil { Button(t("取消", "Cancel")) { store.finish() } }
        Button(t("恢复默认快捷键", "Restore Default Shortcuts")) {
          store.finish()
          confirmingReset = true
        }
        .alert(t("恢复默认快捷键？", "Restore Default Shortcuts?"), isPresented: $confirmingReset) {
          Button(t("取消", "Cancel"), role: .cancel) {}
          Button(t("恢复默认", "Restore Defaults"), role: .destructive) { store.reset() }
        } message: {
          Text(t("所有自定义快捷键都将被清除，导航方向将恢复为左右方向键。", "All custom shortcuts will be removed and navigation will return to left and right arrows."))
        }
      }.padding(12)
    }.onDisappear { store.finish() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
      store.finish()
    }
  }
}
