import SwiftUI

struct ViewerSettings: View {
  @AppStorage("loopImages") private var loopImages = true
  @AppStorage("skipReveal") private var skipReveal = false
  @AppStorage("hideResolution") private var hideResolution = false
  private let info = Bundle.main.infoDictionary ?? [:]

  var body: some View {
    TabView {
      Form {
        Section(t("查看图片", "Viewing")) {
          Toggle(t("循环浏览图片", "Loop through images"), isOn: $loopImages)
          Toggle(t("在标题栏右侧显示图片分辨率", "Show image dimensions in the title bar"),
                 isOn: Binding(get: { !hideResolution }, set: { hideResolution = !$0 }))
          Toggle(t("关闭时在 Finder 中选中当前图片", "Reveal current image in Finder on close"),
                 isOn: Binding(get: { !skipReveal }, set: { skipReveal = !$0 }))
        }
      }.formStyle(.grouped)
        .tabItem { Label(t("通用", "General"), systemImage: "gearshape") }
      VStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
        Text("Mori Viewer").font(.title2.bold())
        Text(version).textSelection(.enabled)
        Text("Powered by Stone Wang").foregroundStyle(.secondary)
        if let path = info["ProjectURL"] as? String, let url = URL(string: path) {
          Link(t("GitHub 项目", "GitHub Project"), destination: url)
          Link(t("查看发布版本", "View Releases"), destination: url.appendingPathComponent("releases"))
            .buttonStyle(.bordered)
        } else {
          Link(t("作者的 GitHub", "Author on GitHub"), destination: URL(string:"https://github.com/w8y56f")!)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .tabItem { Label(t("关于", "About"), systemImage: "info.circle") }
    }.padding(18).frame(width: 500, height: 330)
  }

  private var version: String {
    let number = info["CFBundleShortVersionString"] as? String ?? "—"
    let build = info["CFBundleVersion"] as? String ?? "—"
    let revision = info["SourceRevision"] as? String ?? t("本地构建", "Local build")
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
