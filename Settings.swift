import SwiftUI

struct ViewerSettings: View {
  @ObservedObject private var shortcuts = ShortcutStore.shared
  @State private var navigationConflict = ""
  @AppStorage("viewerLanguage") private var language = "system"
  @AppStorage("viewerScheme") private var scheme = "system"
  @AppStorage("askBeforeSwitching") private var askBeforeSwitching = false
  @AppStorage("rotationSaveMode") private var rotationSaveMode = "confirm"
  @AppStorage("rememberZoom") private var rememberZoom = true
  @AppStorage("blankNavigation") private var blankNavigation = false
  @AppStorage("loopImages") private var loopImages = true
  @AppStorage("skipReveal") private var skipReveal = false
  @AppStorage("hideResolution") private var hideResolution = false
  private let info = Bundle.main.infoDictionary ?? [:]

  var body: some View {
    TabView {
      Form {
        Section {
          Picker(t("语言", "Language"), selection: $language) {
            Text(t("跟随系统", "System")).tag("system")
            Text("简体中文").tag("zh-Hans")
            Text("English").tag("en")
          }
          Picker(t("外观", "Scheme"), selection: $scheme) {
            Text(t("跟随系统", "System")).tag("system")
            Text(t("深色", "Dark")).tag("dark")
            Text(t("浅色", "Light")).tag("light")
          }
        }
        Section(t("保存", "Saving")) {
          Picker(t("旋转保存方式", "Rotation saving"), selection: $rotationSaveMode) {
            Text(t("总是自动保存", "Always Save Automatically")).tag("automatic")
            Text(t("需要确认", "Require Confirmation")).tag("confirm")
          }
          Toggle(t("切换图片前询问是否保存", "Ask to save before switching images"), isOn: $askBeforeSwitching)
            .disabled(rotationSaveMode == "automatic")
        }
        Section(t("查看图片", "Viewing")) {
          Picker(t("导航方向", "Navigation"), selection: Binding(
            get: { shortcuts.mode },
            set: { navigationConflict = shortcuts.selectMode($0) ?? "" }
          )) {
            ForEach(NavigationMode.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          .alert(t("快捷键冲突", "Shortcut conflict"), isPresented: Binding(
            get: { !navigationConflict.isEmpty }, set: { if !$0 { navigationConflict = "" } }
          )) {
            Button(t("确定", "OK")) { navigationConflict = "" }
          } message: { Text(navigationConflict) }
          Toggle(isOn: $blankNavigation) {
            Text(t("点击图片周围的空白区域切换图片", "Click empty space around the image to navigate"))
            Text(t("切换方向跟随上方的导航方向设置。", "Uses the navigation directions selected above."))
              .font(.caption).foregroundStyle(.secondary)
          }
          Toggle(isOn: $rememberZoom) {
            Text(t("应用退出前记住图片的缩放和位置", "Remember image zoom and position until quit"))
            Text(t("再次查看同一张图片时，恢复上次的缩放比例和浏览位置。",
                   "Restore the zoom level and position when you return to an image."))
              .font(.caption).foregroundStyle(.secondary)
          }
          Toggle(t("循环浏览图片", "Loop through images"), isOn: $loopImages)
          Toggle(t("在标题栏右侧显示图片分辨率", "Show image dimensions in the title bar"),
                 isOn: Binding(get: { !hideResolution }, set: { hideResolution = !$0 }))
          Toggle(t("关闭时在 Finder 中选中当前图片", "Reveal current image in Finder on close"),
                 isOn: Binding(get: { !skipReveal }, set: { skipReveal = !$0 }))
        }
        Section {
          Button(t("恢复通用默认设置", "Restore General Defaults"), action: restoreGeneralDefaults)
        }
      }.formStyle(.grouped)
        .tabItem { Label(t("通用", "General"), systemImage: "gearshape") }
      FormatTable().id(language).tabItem { Label(t("图片格式和关联", "Formats & Associations"), systemImage: "tablecells") }
      ShortcutList().tabItem { Label(t("快捷键", "Shortcuts"), systemImage: "keyboard") }
      VStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
        Text(Edition.current.name).font(.title2.bold())
        Text(version).textSelection(.enabled)
        Text("Powered by Stone Wang").foregroundStyle(.secondary)
        Link(t("GitHub 项目", "GitHub Project"), destination: ViewerRelease.project)
        Divider().frame(width: 400)
        if Edition.current == .release { UpdateCheck() }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .tabItem { Label(t("关于", "About"), systemImage: "info.circle") }
    }
    .environment(\.locale, language == "system" ? .autoupdatingCurrent : Locale(identifier: language))
    .padding(18).frame(width: 790, height: 510)
  }

  private func restoreGeneralDefaults() {
    if let conflict = shortcuts.selectMode(.horizontal) {
      navigationConflict = conflict
      return
    }
    language = "system"
    scheme = "system"
    askBeforeSwitching = false
    rotationSaveMode = "confirm"
    rememberZoom = true
    blankNavigation = false
    loopImages = true
    skipReveal = false
    hideResolution = false
  }

  private var version: String {
    let number = info["CFBundleShortVersionString"] as? String ?? "—"
    let build = info["CFBundleVersion"] as? String ?? "—"
    let revision = info["SourceRevision"] as? String ?? t("本地构建", "Local build")
    if Edition.current == .dev { return "\(number) Dev · \(revision)" }
    return t("版本 ", "Version ") + "\(number) (\(build))  ·  \(revision)"
  }
}

func makeSettingsWindow() -> NSWindow {
  let window = NSWindow(contentViewController: NSHostingController(rootView: ViewerSettings()))
  window.styleMask = [.titled, .closable]
  window.title = t("设置", "Settings")
  window.isReleasedWhenClosed = false
  window.center()
  return window
}
