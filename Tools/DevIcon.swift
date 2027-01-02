import AppKit
import CoreImage

let source = NSImage(contentsOfFile: "Design/AppIcon.icns")!
let context = CIContext()
let representations = source.representations.compactMap { $0 as? NSBitmapImageRep }
precondition(representations.count == 10, "Expected all ten macOS icon representations")
for rep in representations {
  let size = Int(rep.size.width)
  let suffix = rep.pixelsWide == size ? "" : "@2x"
  let path = "build/Dev.iconset/icon_\(size)x\(size)\(suffix).png"
  // Tint each native resolution directly, preserving alpha and white artwork.
  let orange = CIImage(cgImage: rep.cgImage!).applyingFilter("CIColorMatrix", parameters: [
    "inputRVector": CIVector(x: 0.12, y: 0, z: 0, w: 0.88),
    "inputGVector": CIVector(x: 0.81, y: 0, z: 0, w: 0.19),
    "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0)
  ])
  try context.writePNGRepresentation(of: orange, to: URL(fileURLWithPath: path),
    format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
}
