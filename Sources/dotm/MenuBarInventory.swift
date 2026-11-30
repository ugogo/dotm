import AppKit

struct BarItem {
  let bundleID: String
  let name: String
  let frame: CGRect  // screen points, top-left origin (AX coordinates)
  let element: AXUIElement
}

struct AppRef: Sendable { let pid: pid_t; let bundleID: String; let name: String }
extension BarItem: @unchecked Sendable {}

/// Reads menu bar items through Accessibility. Hidden items are not reported reliably,
/// so callers read while nothing is hidden. A full scan (~2 s over all apps) runs off the main thread;
/// later reads only query the pids that had an extras bar.
@MainActor
enum MenuBarInventory {
  private static var barPIDs: Set<pid_t> = []
  private nonisolated static let agent = "com.apple.MenuBarAgent"

  /// Full scan of every running app, off the main thread. Remembers which pids have menu bar items.
  static func scan() async -> (items: [BarItem], clock: BarItem?) {
    let apps = refs(nil), blocked = SystemItems.blocked
    let t0 = Date()
    let r = await Task.detached { read(apps, blocked: blocked) }.value
    barPIDs = r.pids
    NSLog("dotm: full scan %d apps, %d bar pids, %.0f ms", apps.count, r.pids.count, Date().timeIntervalSince(t0) * 1000)
    return (r.items, r.clock)
  }

  /// Quick read of the pids known from the last scan, plus running apps already in `known`
  /// (a known app relaunched since the scan has a new pid). Off the main thread: MenuBarAgent can take seconds.
  static func read(known: [String] = Settings.order) async -> (items: [BarItem], clock: BarItem?) {
    let t0 = Date()
    let pids = barPIDs.union(NSWorkspace.shared.runningApplications.filter { known.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier))
    let apps = refs(pids), blocked = SystemItems.blocked
    let r = await Task.detached { read(apps, blocked: blocked) }.value
    NSLog("dotm: targeted read %.0f ms", Date().timeIntervalSince(t0) * 1000)
    return (r.items, r.clock)
  }

  private static func refs(_ only: Set<pid_t>?) -> [AppRef] {
    NSWorkspace.shared.runningApplications.compactMap { app in
      guard app.activationPolicy != .prohibited, only?.contains(app.processIdentifier) ?? true else { return nil }
      return AppRef(pid: app.processIdentifier, bundleID: app.bundleIdentifier ?? "pid.\(app.processIdentifier)", name: app.localizedName ?? "?")
    }
  }

  /// `items`: apps (first item per app) and MenuBarAgent's own items (`system.*`), in x order. `clock`: rightmost item of all.
  private nonisolated static func read(_ apps: [AppRef], blocked: Set<Int>?) -> (items: [BarItem], clock: BarItem?, pids: Set<pid_t>) {
    var all: [BarItem] = [], pids = Set<pid_t>()
    let main = CGDisplayBounds(CGMainDisplayID())  // other displays' bars repeat the same items
    for app in apps {
      let el = AXUIElementCreateApplication(app.pid)
      AXUIElementSetMessagingTimeout(el, app.bundleID == agent ? 1.5 : 0.25)  // MenuBarAgent answers slowly
      guard let bar = attr(el, "AXExtrasMenuBar"),
        let kids = attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { continue }
      pids.insert(app.pid)
      for k in kids {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = attr(k, kAXPositionAttribute), let sv = attr(k, kAXSizeAttribute),
          AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { continue }
        let frame = CGRect(origin: p, size: s)
        guard main.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
        // An Apple process can draw an item its app name doesn't describe (SystemUIServer: Siri, VPN...).
        let title = app.bundleID.hasPrefix("com.apple.") ? [kAXTitleAttribute, kAXDescriptionAttribute].lazy
          .compactMap { attr(k, $0) as? String }.first { !$0.isEmpty } : nil
        all.append(BarItem(bundleID: app.bundleID, name: title ?? app.name, frame: frame, element: k))
      }
    }
    all.sort { $0.frame.minX < $1.frame.minX }
    var seen = Set<String>()
    let owned = all.filter { $0.bundleID != agent && $0.bundleID != "dev.ugogo.dotm" && seen.insert($0.bundleID).inserted }
    let system = SystemItems.label(Array(all.filter { $0.bundleID == agent }.dropLast()), blocked: blocked)  // last one is the clock
    return ((owned + system).sorted { $0.frame.minX < $1.frame.minX }, all.last, pids)
  }

  /// Each item's current frame (nil if unreadable), read off the main thread: MenuBarAgent can take seconds.
  static func frames(_ items: [BarItem]) async -> [CGRect?] {
    await Task.detached {
      items.map { item -> CGRect? in
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = attr(item.element, kAXPositionAttribute), let sv = attr(item.element, kAXSizeAttribute),
          AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
      }
    }.value
  }

  static func press(_ item: BarItem) async {
    // MenuBarAgent's own items (battery, Wi-Fi...) have no AXPress; a plain click opens them.
    if AXUIElementPerformAction(item.element, kAXPressAction as CFString) != .success {
      await click(at: CGPoint(x: item.frame.midX, y: item.frame.midY))
    }
  }

  static func click(at p: CGPoint) async {
    for t in [CGEventType.leftMouseDown, .leftMouseUp] {
      CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
      try? await Task.sleep(for: .milliseconds(40))
    }
  }

  private nonisolated static func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
  }
}
