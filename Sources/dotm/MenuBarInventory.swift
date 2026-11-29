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

  /// Full scan of every running app, off the main thread. Remembers which pids have menu bar items.
  static func scan() async -> (items: [BarItem], clock: BarItem?) {
    let apps = refs(nil)
    let t0 = Date()
    let r = await Task.detached { read(apps) }.value
    barPIDs = r.pids
    NSLog("dotm: full scan %d apps, %d bar pids, %.0f ms", apps.count, r.pids.count, Date().timeIntervalSince(t0) * 1000)
    return (r.items, r.clock)
  }

  /// Quick read of the pids known from the last scan, plus running apps already in `known`
  /// (a known app relaunched since the scan has a new pid).
  static func read(known: [String] = Settings.order) -> (items: [BarItem], clock: BarItem?) {
    let t0 = Date()
    let pids = barPIDs.union(NSWorkspace.shared.runningApplications.filter { known.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier))
    let r = read(refs(pids))
    NSLog("dotm: targeted read %.0f ms", Date().timeIntervalSince(t0) * 1000)
    return (r.items, r.clock)
  }

  private static func refs(_ only: Set<pid_t>?) -> [AppRef] {
    NSWorkspace.shared.runningApplications.compactMap { app in
      guard app.activationPolicy != .prohibited, only?.contains(app.processIdentifier) ?? true else { return nil }
      return AppRef(pid: app.processIdentifier, bundleID: app.bundleIdentifier ?? "pid.\(app.processIdentifier)", name: app.localizedName ?? "?")
    }
  }

  /// `items`: third-party apps (first item per app) in x order. `clock`: rightmost item of all.
  private nonisolated static func read(_ apps: [AppRef]) -> (items: [BarItem], clock: BarItem?, pids: Set<pid_t>) {
    var all: [BarItem] = [], pids = Set<pid_t>()
    for app in apps {
      let el = AXUIElementCreateApplication(app.pid)
      AXUIElementSetMessagingTimeout(el, 0.25)
      guard let bar = attr(el, "AXExtrasMenuBar"),
        let kids = attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { continue }
      pids.insert(app.pid)
      for k in kids {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = attr(k, kAXPositionAttribute), let sv = attr(k, kAXSizeAttribute),
          AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { continue }
        all.append(BarItem(bundleID: app.bundleID, name: app.name, frame: CGRect(origin: p, size: s), element: k))
      }
    }
    all.sort { $0.frame.minX < $1.frame.minX }
    var seen = Set<String>()
    let items = all.filter {
      !$0.bundleID.hasPrefix("com.apple.") && $0.bundleID != "dev.ugogo.dotm" && seen.insert($0.bundleID).inserted
    }
    return (items, all.last, pids)
  }

  static func press(_ item: BarItem) {
    AXUIElementPerformAction(item.element, kAXPressAction as CFString)
  }

  private nonisolated static func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
  }
}
