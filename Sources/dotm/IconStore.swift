import AppKit
import ScreenCaptureKit

/// Menu bar icon captures (ScreenCaptureKit), cached on disk; falls back to the app icon.
@MainActor
final class IconStore {
  static let shared = IconStore()
  private var cache: [String: NSImage] = [:]
  private let dir: URL = {
    let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("dotm/icons")
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
  }()

  func image(_ id: String) -> NSImage {
    if let c = cache[id] { return c }
    if let img = NSImage(contentsOf: dir.appendingPathComponent("\(id).png")),
      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil), !Self.isBlank(cg) {  // blank ones predate the check
      cache[id] = img; return img
    }
    // Cached too: a fresh NSImage on every redraw makes SwiftUI re-decode it and flicker.
    let img = SystemItems.item(id).flatMap { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.name) }
      ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
      ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
    cache[id] = img
    return img
  }

  /// Crops each item out of one screenshot of the main display's menu bar. Call while items are visible.
  func capture(_ items: [BarItem]) async {
    // Capture MenuBarAgent's "Menubar" window alone: transparent background, no wallpaper behind the glyphs.
    guard CGPreflightScreenCaptureAccess(), !items.isEmpty,
      let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
      let bar = content.windows.first(where: { $0.title == "Menubar" && $0.frame.minX == 0 && $0.frame.minY == 0 }) else { return }
    let scale = NSScreen.main?.backingScaleFactor ?? 2
    let cfg = SCStreamConfiguration()
    cfg.width = Int(bar.frame.width * scale)
    cfg.height = Int(bar.frame.height * scale)
    cfg.showsCursor = false
    cfg.ignoreShadowsSingleWindow = true
    guard let shot = try? await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(desktopIndependentWindow: bar), configuration: cfg) else { return }
    // The frames come from a scan that ends seconds before the shot; an item that moved in between would crop its
    // neighbour, so only crop items still where the scan saw them. Skipped ones keep their previous capture.
    let now = await MenuBarInventory.frames(items)
    var saved = 0
    for (item, frame) in zip(items, now) {
      let r = CGRect(x: item.frame.minX * scale, y: item.frame.minY * scale, width: item.frame.width * scale, height: item.frame.height * scale)
      guard item.frame.width > 4, frame == item.frame,
        let crop = shot.cropping(to: r.intersection(CGRect(x: 0, y: 0, width: shot.width, height: shot.height))),
        !Self.isBlank(crop) else { continue }  // not painted yet: an empty slot would show as a gap
      let rep = NSBitmapImageRep(cgImage: crop)
      guard let png = rep.representation(using: .png, properties: [:]) else { continue }
      try? png.write(to: dir.appendingPathComponent("\(item.bundleID).png"))
      cache[item.bundleID] = NSImage(data: png)
      saved += 1
    }
    NSLog("dotm: captured %d of %d icons (others moved or blank)", saved, items.count)
  }

  /// True if every pixel is fully transparent.
  nonisolated static func isBlank(_ img: CGImage) -> Bool {
    let w = img.width, h = img.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let data = ctx.data else { return false }
    let bytes = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: w * h)
    return !bytes.contains { $0 > 8 }  // ignore near-zero anti-aliasing noise
  }
}
