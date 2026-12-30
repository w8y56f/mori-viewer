import Foundation

enum WindowSizing {
  private static let key = "normalWindowFrameSize"

  static func save(_ size: CGSize, defaults: UserDefaults = .standard) {
    defaults.set([Double(size.width), Double(size.height)], forKey: key)
  }

  static func restored(defaultFrame: CGSize, minimum: CGSize, available: CGSize,
                       defaults: UserDefaults = .standard) -> CGSize {
    var size = defaultFrame
    if let saved = defaults.array(forKey: key) as? [Double], saved.count == 2,
       saved.allSatisfy({ $0.isFinite && $0 > 0 }) {
      size = CGSize(width: saved[0], height: saved[1])
    }
    return CGSize(width: min(available.width, max(minimum.width, size.width)),
                  height: min(available.height, max(minimum.height, size.height)))
  }
}
