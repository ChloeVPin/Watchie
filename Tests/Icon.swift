import AppKit

// Resolve the installed bundle through the same workspace service Finder uses.
let app = NSApplication.shared
let path = URL(filePath: "work/Build/Build/Products/Release/Watchie.app").standardizedFileURL
precondition(
  Bundle(url: path)?.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "Watchie")
let icon = NSWorkspace.shared.icon(forFile: path.path)
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
  NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
    for points in [16, 32, 64, 128, 256, 512] {
      for scale in [1, 2] {
        let size = points * scale
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: points, height: points)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(origin: .zero, size: rep.size))
        NSGraphicsContext.restoreGraphicsState()
        let spans = (0..<size).filter {
          (rep.colorAt(x: $0, y: size / 2)?.alphaComponent ?? 0) > 0.5
        }
        precondition(!spans.isEmpty && spans.first! > 0 && spans.last! < size - 1)
        print(appearance.rawValue, points, scale, spans.count)
        try! rep.representation(using: .png, properties: [:])!.write(
          to: URL(filePath: "work/\(appearance.rawValue)-\(points)@\(scale)x.png"))
      }
    }
  }
}
