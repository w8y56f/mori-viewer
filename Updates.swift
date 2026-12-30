import SwiftUI

enum ViewerRelease {
  static let repository = "w8y56f/mori-viewer"
  static let project = URL(string: "https://github.com/" + repository)!
  static let releases = project.appendingPathComponent("releases")

  struct Release: Decodable {
    let tagName: String
  }

  enum Status: Equatable {
    case idle, checking, empty, current, newer(String), failed
  }

  static func compare(_ data: Data, installed: String) throws -> Status {
    let releases = try JSONDecoder().decode([Release].self, from: data)
    guard let release = releases.first else { return .empty }
    func components(_ value: String) throws -> [Int] {
      let number = value.hasPrefix("v") ? String(value.dropFirst()) : value
      let parts = number.split(separator: ".", omittingEmptySubsequences: false)
      guard !parts.isEmpty else { throw URLError(.cannotParseResponse) }
      return try parts.map {
        guard let n = Int($0), n >= 0 else { throw URLError(.cannotParseResponse) }
        return n
      }
    }
    let local = try components(installed)
    let remote = try components(release.tagName)
    for i in 0..<max(local.count, remote.count) {
      let a = i < local.count ? local[i] : 0
      let b = i < remote.count ? remote[i] : 0
      if a != b { return b > a ? .newer(release.tagName) : .current }
    }
    return .current
  }

  static func check(installed: String) async -> Status {
    await Task.detached {
      let process = Process()
      let pipe = Pipe()
      let paths = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]
      guard let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
        return Status.failed
      }
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = ["release", "list", "--repo", "github.com/" + repository,
                           "--exclude-drafts", "--exclude-pre-releases", "--limit", "1", "--json", "tagName"]
      process.environment = ProcessInfo.processInfo.environment.merging(
        ["GH_PROMPT_DISABLED":"1", "GH_NO_UPDATE_NOTIFIER":"1"]) { _, new in new }
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      do {
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return .failed }
        return try compare(data, installed: installed)
      } catch { return .failed }
    }.value
  }
}

struct UpdateCheck: View {
  @State private var status = ViewerRelease.Status.idle
  @AppStorage("lastReleaseCheck") private var lastCheck = 0.0

  var body: some View {
    VStack(spacing: 10) {
      if lastCheck > 0 {
        Text(t("上次检查 ", "Last checked ") + Date(timeIntervalSince1970: lastCheck)
          .formatted(date: .numeric, time: .shortened)).foregroundStyle(.secondary)
      }
      HStack {
        Button(status == .checking ? t("正在检查…", "Checking…") : t("检查软件更新", "Check for Updates")) {
          status = .checking
          Task {
            let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            status = await ViewerRelease.check(installed: installed)
            if status != .failed { lastCheck = Date().timeIntervalSince1970 }
          }
        }.disabled(status == .checking)
        Link(t("查看发布版本", "View Releases"), destination: ViewerRelease.releases)
      }
      switch status {
      case .empty: Text(t("暂无正式发布版本", "No stable releases yet"))
      case .current: Text(t("已是最新版本", "You’re up to date"))
      case .newer(let tag):
        Link(t("下载新版本 ", "Download ") + tag,
             destination: ViewerRelease.releases.appendingPathComponent("tag").appendingPathComponent(tag))
      case .failed: Text(t("检查失败，请检查网络、GitHub CLI 登录和仓库访问权限。", "Check your connection, GitHub CLI login and repository access."))
      default: EmptyView()
      }
    }
  }
}
