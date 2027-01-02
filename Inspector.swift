import SwiftUI
import UniformTypeIdentifiers
import CoreServices

struct ImageMetadata {
  let type: String
  let bytes: Int?
  let created, modified, opened: Date?
  let tags: [String]?

  init(url: URL) {
    let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [
      .contentTypeKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey, .tagNamesKey
    ])
    switch values?.contentType {
    case .jpeg: type = "JPEG"
    case .tiff: type = "TIFF"
    default: type = values?.contentType?.preferredFilenameExtension?.uppercased()
      ?? url.pathExtension.uppercased()
    }
    bytes = values?.fileSize
    created = values?.creationDate
    modified = values?.contentModificationDate
    tags = values?.tagNames
    opened = MDItemCreateWithURL(nil, url as CFURL).flatMap {
      MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date
    }
  }

  static func ratio(_ dimensions: String) -> String {
    let parts = dimensions.components(separatedBy: " × ").compactMap(Int.init)
    guard parts.count == 2, parts.allSatisfy({ $0 > 0 }) else { return "—" }
    var (a, b) = (parts[0], parts[1])
    while b != 0 { (a, b) = (b, a % b) }
    return "\(parts[0] / a):\(parts[1] / a)"
  }
}

struct ImageInspector: View {
  var url: URL?
  var metadata: ImageMetadata?
  var dimensions = ""
  var close: () -> Void = {}

  private func date(_ value: Date?) -> String {
    guard let value else { return "—" }
    let format = DateFormatter()
    format.locale = Locale(identifier: chinese ? "zh_CN" : "en_US")
    format.dateStyle = .medium
    format.timeStyle = .medium
    return format.string(from: value)
  }

  private func row(_ label: String, _ value: String) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack {
        Text(label).foregroundStyle(.secondary).fixedSize()
        Spacer(minLength: 8)
        Text(value).fixedSize()
      }
      VStack(alignment: .leading, spacing: 3) {
        Text(label).foregroundStyle(.secondary)
        Text(value)
      }
    }.font(.callout)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(t("图片信息", "Image Info")).font(.headline)
        Spacer()
        Button(action: close) { Image(systemName: "xmark.circle.fill") }
          .buttonStyle(.plain).foregroundStyle(.secondary)
          .help(t("关闭信息面板", "Close inspector"))
      }.padding(14)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          if let url {
            VStack(alignment: .leading, spacing: 4) {
              Text(url.lastPathComponent).font(.title3.weight(.semibold))
              if let metadata {
                let size = metadata.bytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "—"
                Text(metadata.type + t(" 图片 · ", " image · ") + size).foregroundStyle(.secondary)
              }
            }
            Divider()
            row(t("创建时间", "Created"), date(metadata?.created))
            row(t("修改时间", "Modified"), date(metadata?.modified))
            row(t("上次打开", "Last opened"), date(metadata?.opened))
            Divider()
            row(t("分辨率", "Dimensions"), dimensions.isEmpty ? "—" : dimensions)
            row(t("宽高比", "Aspect ratio"), ImageMetadata.ratio(dimensions))
            Divider()
            Text(t("标签", "Tags")).font(.headline)
            Text(metadata?.tags.map { $0.isEmpty ? t("无", "None") : $0.joined(separator: " · ") } ?? "—")
          } else {
            Text(t("未打开图片", "No image open")).foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).textSelection(.enabled)
      }
    }.background(Color(nsColor: .windowBackgroundColor))
      .overlay(alignment: .leading) { Divider() }
  }
}
