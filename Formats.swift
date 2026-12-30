import SwiftUI
import UniformTypeIdentifiers

struct PictureFormat: Identifiable {
  let id: Int
  let ext: String
  let zh: String
  let en: String
  var purpose: String { t(zh, en) }
  let common: Bool
  var rotation: RotationSupport { RotationSupport(ext) }

  static let all: [PictureFormat] = {
    var rows = [PictureFormat]()
    func add(_ names: String, _ common: Bool, _ zh: String, _ en: String) {
      for name in names.split(separator: " ") {
        rows.append(
          PictureFormat(id: rows.count + 1, ext: String(name), zh: zh, en: en, common: common))
      }
    }
    add("jpg jpeg", true, "数码照片和网页图片", "Digital photos and web images")
    add("png", true, "透明图形和屏幕截图", "Transparent graphics and screenshots")
    add("webp", true, "网页压缩图片", "Compressed web images")
    add("gif", true, "网页动画和表情", "Web animations and emoji")
    add("heic heif", true, "手机高效压缩照片", "High-efficiency phone photos")
    add("avif", true, "高压缩率网页图片", "High-efficiency web images")
    add("svg", true, "可缩放的矢量图标和插画", "Scalable vector icons and illustrations")
    add("bmp", true, "Windows 位图", "Windows bitmaps")
    add("tif tiff", false, "扫描和印刷图像（首页）", "Scans and print images (first page)")
    add("ico", false, "Windows 应用和网站图标", "Windows app icons and favicons")
    add("icns", false, "macOS 应用图标", "macOS app icons")
    add("cur", false, "Windows 静态鼠标指针", "Static Windows cursors")
    add("jfif jpe", false, "JPEG 照片的其他扩展名", "Alternate JPEG photo extensions")
    add("psd", false, "Photoshop 设计稿合成预览", "Photoshop composite preview")
    add("tga", false, "游戏和三维模型纹理", "Game and 3D model textures")
    add("jp2", false, "JPEG 2000 数字存档图像", "JPEG 2000 archival images")
    add("exr", false, "高动态范围渲染图", "High dynamic range renders")
    add("dng", false, "数字负片和 Apple ProRAW", "Digital negatives and Apple ProRAW")
    add("cr2 cr3", false, "佳能相机 RAW 照片", "Canon RAW photos")
    add("nef", false, "尼康相机 RAW 照片", "Nikon RAW photos")
    add("arw", false, "索尼相机 RAW 照片", "Sony RAW photos")
    return rows
  }()
  static let extensions = Set(all.map(\.ext))
  static let types = all.compactMap { UTType(filenameExtension: $0.ext) }
}

struct FormatTable: View {
  @State private var copyStatus: Bool?

  private func copyDutiConfiguration() {
    guard let bundleID = Bundle.main.bundleIdentifier,
      let documents = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]]
    else { copyStatus = false; return }

    let identifiers = Set(documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] })
    let configuration = identifiers.sorted().map { "\(bundleID) \($0) viewer" }.joined(separator: "\n")
    guard !configuration.isEmpty else { copyStatus = false; return }
    NSPasteboard.general.clearContents()
    copyStatus = NSPasteboard.general.setString(configuration + "\n", forType: .string)
  }

  @State private var column = 0
  @State private var ascending = true
  @State private var filters = ["", "", ""]
  @State private var common = 0
  @State private var rotation = 0
  private let labels = [t("序号", "No."), t("扩展名", "Extension"), t("用途", "Usage"), t("常用", "Common"), t("旋转保存", "Save rotation")]

  private var rows: [PictureFormat] {
    PictureFormat.all.filter { row in
      let values = [String(row.id), "." + row.ext, row.purpose]
      return (common == 0 || row.common == (common == 1))
        && (rotation == 0 || rotation == row.rotation.group)
        && filters.indices.allSatisfy {
          filters[$0].isEmpty || values[$0].localizedCaseInsensitiveContains(filters[$0])
        }
    }.sorted { a, b in
      let order: ComparisonResult
      switch column {
      case 1: order = a.ext.localizedStandardCompare(b.ext)
      case 2: order = a.purpose.localizedStandardCompare(b.purpose)
      case 4:
        let left = a.rotation.rawValue, right = b.rotation.rawValue
        order = left == right ? .orderedSame : (left < right ? .orderedAscending : .orderedDescending)
      case 3:
        order =
          a.common == b.common ? .orderedSame : (a.common ? .orderedAscending : .orderedDescending)
      default: order = a.id < b.id ? .orderedAscending : .orderedDescending
      }
      if order == .orderedSame { return a.id < b.id }
      return ascending ? order == .orderedAscending : order == .orderedDescending
    }
  }

  private func header(_ i: Int) -> some View {
    Button {
      ascending = column == i ? !ascending : true
      column = i
    } label: {
      HStack(spacing: 3) {
        Text(labels[i]).fontWeight(.medium)
        Image(
          systemName: column == i
            ? (ascending ? "chevron.up" : "chevron.down") : "chevron.up.chevron.down"
        )
        .font(.caption2).foregroundStyle(column == i ? Color.accentColor : .secondary)
      }
    }.buttonStyle(.plain)
  }

  var body: some View {
    let results = rows
    VStack {
      VStack(spacing: 0) {
        HStack {
          header(0).frame(width: 64, alignment: .leading)
          header(1).frame(width: 104, alignment: .leading)
          header(2).frame(maxWidth: .infinity, alignment: .leading)
          header(3).frame(width: 102)
          header(4).frame(width: 128)
        }.padding(10).background(Color.accentColor.opacity(0.09))
        HStack {
          ForEach(0..<3, id: \.self) { i in
            TextField(t("筛选", "Filter"), text: $filters[i]).accessibilityLabel(labels[i])
              .frame(width: i == 0 ? 64 : i == 1 ? 104 : nil)
          }
          Picker(labels[3], selection: $common) {
            Text(t("全部", "All")).tag(0)
            Text(t("是", "Yes")).tag(1)
            Text(t("否", "No")).tag(2)
          }.labelsHidden().frame(width: 102)
          Picker(labels[4], selection: $rotation) {
            Text(t("全部", "All")).tag(0)
            Text(t("支持", "Supported")).tag(1)
            Text(t("条件支持", "Conditional")).tag(2)
            Text(t("不支持", "Unsupported")).tag(3)
          }.labelsHidden().frame(width: 128)
        }.padding(10)
        Divider()
        ScrollView {
          VStack(spacing: 0) {
            ForEach(Array(results.enumerated()), id: \.element.id) { index, row in
              HStack {
                Text(String(row.id)).monospacedDigit().frame(width: 64, alignment: .leading)
                Text("." + row.ext).monospaced().frame(width: 104, alignment: .leading)
                Text(row.purpose).frame(maxWidth: .infinity, alignment: .leading)
                Text(row.common ? t("是", "Yes") : t("否", "No")).frame(width: 102)
                  .foregroundStyle(row.common ? Color.primary : .secondary)
                Text(row.rotation.label).frame(width: 128)
                  .foregroundStyle(row.rotation == .supported ? Color.green :
                    row.rotation == .unavailable ? Color.secondary : Color.orange)
              }.padding(.horizontal, 10).padding(.vertical, 7)
                .background(index.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.04))
            }
            if results.isEmpty { Text(t("没有匹配的格式", "No matching formats")).padding() }
          }
        }
      }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.quaternary))
      HStack {
        Text(t("显示", "Showing") + " \(results.count) / \(PictureFormat.all.count)")
        Spacer()
        Text(t("同一目录下的受支持图片会纳入浏览扫描。", "Supported images in the same folder are included in browsing."))
          .font(.caption)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
        Spacer()
        Button(t("重置", "Reset")) {
          filters = ["", "", ""]
          common = 0
          rotation = 0
          column = 0
          ascending = true
        }
      }
      HStack {
        Text(t("保存为文本文件后运行 duti 文件名。", "Save as a text file, then run duti with its filename."))
          .font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        if let copyStatus {
          Text(copyStatus ? t("已复制", "Copied") : t("复制失败", "Copy failed"))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Button(t("复制 duti 配置", "Copy duti Configuration"), action: copyDutiConfiguration)
      }
    }.padding(14)
  }
}
