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
    if let img = NSImage(contentsOf: dir.appendingPathComponent("\(id).png")) { cache[id] = img; return img }
    // Cached too: a fresh NSImage on every redraw makes SwiftUI re-decode it and flicker.
    let img = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
      ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
    cache[id] = img
    return img
  }

  /// Crops each item out of one screenshot of the main display's menu bar. Call while items are visible.
  func capture(_ items: [BarItem]) async {
    guard CGPreflightScreenCaptureAccess(), !items.isEmpty,
      let content = try? await SCShareableContent.current,
      let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { return }
    let scale = NSScreen.main?.backingScaleFactor ?? 2
    let cfg = SCStreamConfiguration()
    cfg.sourceRect = CGRect(x: 0, y: 0, width: CGFloat(display.width), height: 40)
    cfg.width = Int(CGFloat(display.width) * scale)
    cfg.height = Int(40 * scale)
    cfg.showsCursor = false
    guard let shot = try? await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: cfg) else { return }
    for item in items {
      let r = CGRect(x: item.frame.minX * scale, y: item.frame.minY * scale, width: item.frame.width * scale, height: item.frame.height * scale)
      guard item.frame.width > 4, let crop = shot.cropping(to: r.intersection(CGRect(x: 0, y: 0, width: shot.width, height: shot.height))) else { continue }
      let rep = NSBitmapImageRep(cgImage: crop)
      guard let png = rep.representation(using: .png, properties: [:]) else { continue }
      try? png.write(to: dir.appendingPathComponent("\(item.bundleID).png"))
      cache[item.bundleID] = NSImage(data: png)
    }
  }
}
