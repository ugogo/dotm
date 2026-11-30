import AppKit
import Combine
import Observation
import ServiceManagement

/// Owns the desired state (order, hidden set) and keeps the menu bar in line with it.
@MainActor @Observable
final class Controller {
  var order = Settings.order
  var hidden = Set(Settings.hidden)
  var iconRevision = 0
  var launchAtLogin = SMAppService.mainApp.status == .enabled
  var menuIcon = Settings.menuIcon {
    didSet { Settings.menuIcon = menuIcon; onMenuIconChange?(menuIcon) }
  }
  /// Whether the real menu bar is dark, so shelves and the panel match the captured glyph colours.
  var barIsDark = true
  @ObservationIgnored var onMenuIconChange: ((MenuIcon) -> Void)?

  @ObservationIgnored private let visibility = MenuBarVisibility()
  @ObservationIgnored private var clock: BarItem?
  @ObservationIgnored private var syncing = false
  @ObservationIgnored private var syncAgain = false
  @ObservationIgnored private var pendingRescan = false
  @ObservationIgnored private var syncTask: Task<Void, Never>?
  @ObservationIgnored private var liftTask: Task<Void, Never>?
  @ObservationIgnored private var liftMonitor: Any?
  @ObservationIgnored private var clockMonitor: Any?
  @ObservationIgnored private var lifted = false
  @ObservationIgnored private var liftBundle = ""
  @ObservationIgnored private var runningWatch: AnyCancellable?
  @ObservationIgnored private var lastRunning = Set<String>()
  /// MenuBarAgent items (battery, Wi-Fi...) seen on the last rescan: the system counterpart of a running app.
  @ObservationIgnored private var systemShown = Set<String>()
  private let ownID = Bundle.main.bundleIdentifier ?? "dev.ugogo.dotm"
  /// Apple processes whose app name doesn't say which menu bar item they draw (and whose AX title doesn't either).
  private let appleNames = ["com.apple.campo": "Spotlight", "com.apple.TextInputMenuAgent": "Input Menu"]
  /// AX titles of Apple items from the last rescan (SystemUIServer draws Siri, VPN... and only its first counts).
  @ObservationIgnored private var itemNames: [String: String] = [:]

  var visibleIDs: [String] { order.filter { !hidden.contains($0) } }
  var hiddenIDs: [String] { order.filter { hidden.contains($0) } }
  private func isFixed(_ id: String) -> Bool { id.hasPrefix("com.apple.") || SystemItems.isSystem(id) }
  func isRunning(_ id: String) -> Bool { systemShown.contains(id) || runningIDs().contains(id) }
  func name(_ id: String) -> String {
    if let n = SystemItems.item(id)?.name ?? appleNames[id] ?? itemNames[id] { return n }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
    return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
  }

  // MARK: lifecycle

  func start() {
    lastRunning = runningIDs()
    runningWatch = NSWorkspace.shared.publisher(for: \.runningApplications).dropFirst()
      .debounce(for: .seconds(1.5), scheduler: RunLoop.main).sink { [weak self] _ in
        MainActor.assumeIsolated { self?.runningChanged() }
      }
    clockMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
      Task { @MainActor in await self?.clockClicked() }
    }
    requestSync(after: 0)
  }

  func stop() { visibility.release() }

  func setLaunchAtLogin(_ on: Bool) {
    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
    catch { NSLog("dotm: login item: %@", "\(error)") }
    launchAtLogin = SMAppService.mainApp.status == .enabled
  }

  // MARK: arranger edits

  /// Moves `id` into a section, before `target` (or to the end of the section).
  func move(_ id: String, toHidden: Bool, before target: String?) {
    guard order.contains(id), id != target else { return }
    order.removeAll { $0 == id }
    if toHidden { hidden.insert(id) } else { hidden.remove(id) }
    if let target, let i = order.firstIndex(of: target) {
      order.insert(id, at: i)
    } else {
      let last = order.lastIndex { hidden.contains($0) == toHidden }
      order.insert(id, at: last.map { $0 + 1 } ?? order.count)
    }
    Settings.order = order
    Settings.hidden = Array(hidden)
    requestSync(after: 1, rescan: false)  // no unhide/rescan: that made every icon flash on each edit
  }

  // MARK: sync ([unhide -> read -> capture] -> reorder -> hide)

  /// Debounced. `rescan` unhides everything to read and capture the bar (arranger opening, new menu bar app),
  /// since items that appeared while hiding are only visible unhidden; edits skip it.
  func requestSync(after seconds: Double, rescan: Bool = true) {
    pendingRescan = pendingRescan || rescan
    syncTask?.cancel()
    syncTask = Task {
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { await sync() }
    }
  }

  private func sync() async {
    if syncing { syncAgain = true; return }
    syncing = true
    repeat {
      syncAgain = false
      await endLift(reapply: false)
      if pendingRescan {
        pendingRescan = false
        let wasActive = visibility.isActive
        visibility.release()
        if wasActive { try? await Task.sleep(for: .milliseconds(700)) }
        let snap = await MenuBarInventory.scan()
        clock = snap.clock
        await IconStore.shared.capture(snap.items)
        let items = await addSystemItems(to: snap.items)
        let seen = items.map(\.bundleID)
        for i in items where i.bundleID.hasPrefix("com.apple.") { itemNames[i.bundleID] = i.name }
        let system = Set(seen.filter(SystemItems.isSystem))
        if !system.isEmpty { systemShown = system }  // empty = not identified this time; keep hiding what we knew
        let merged = Logic.pinFixed(order: Logic.merge(order: order, seen: seen), seen: seen, fixed: isFixed)
        if merged != order { order = merged; Settings.order = merged }
        iconRevision += 1
      } else {
        await applyHiding()  // show items just moved to Visible before ordering them
        try? await Task.sleep(for: .milliseconds(500))
      }
      // Apple's items keep macOS's order: system items are named from its saved positions, which a ⌘-drag could
      // outdate, and Siri/Spotlight/input joined `order` late, so their slots there were never chosen by the user.
      let movable = visibleIDs.filter { !isFixed($0) }
      for _ in 0..<2 where await ItemMover.reorder(desired: movable) {}  // capped: two passes per sync
      await applyHiding()
    } while syncAgain
    syncing = false
  }

  /// Items macOS shows without a Control Center pref (Now Playing, Focus) throw off the system items' count, so they
  /// go unnamed. Any assertion hides exactly those: read the system items again under one that hides nothing else.
  private func addSystemItems(to items: [BarItem]) async -> [BarItem] {
    guard !items.contains(where: { SystemItems.isSystem($0.bundleID) }),
      SystemItems.expected(prefs: SystemItems.prefs(), blocked: nil).contains(where: { $0 != nil }) else { return items }
    await visibility.show(allowing: runningIDs().union(order).union([ownID]).filter { !SystemItems.isSystem($0) }.sorted())
    try? await Task.sleep(for: .milliseconds(700))
    let system = await MenuBarInventory.read().items.filter { SystemItems.isSystem($0.bundleID) }
    await IconStore.shared.capture(system)
    visibility.release()  // back to the bare bar the rest of the rescan expects
    try? await Task.sleep(for: .milliseconds(500))
    return (items + system).sorted { $0.frame.minX < $1.frame.minX }
  }

  private func runningChanged() {
    let now = runningIDs()
    let added = now.subtracting(lastRunning)
    lastRunning = now
    guard !added.isEmpty else { return }
    let agentLaunched = NSWorkspace.shared.runningApplications.contains {
      $0.activationPolicy == .accessory && $0.bundleIdentifier.map(added.contains) == true
    }
    if agentLaunched { requestSync(after: 1) } else if visibility.isActive, !lifted { Task { await applyHiding() } }
  }

  /// Hide every hidden-set app or system item that is present; everything else (running or known) stays allowed.
  private func applyHiding(extra: Set<String> = []) async {
    let running = runningIDs().union(systemShown)
    let hide = hidden.subtracting(extra)
    guard !hide.isDisjoint(with: running) else { visibility.release(); return }
    let bundles = running.union(order).union([ownID]).subtracting(hide).filter { !SystemItems.isSystem($0) }
    await visibility.show(allowing: bundles.sorted(), blocking: Set(hide.compactMap { SystemItems.item($0)?.number }))
  }

  private func runningIDs() -> Set<String> {
    Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
  }

  // MARK: temporary lifts (open a hidden app's menu, clock click)

  /// Unhides `id`, presses its menu bar item, re-hides after the next click elsewhere (15 s fallback).
  func openHidden(_ id: String) async {
    lifted = true
    liftBundle = SystemItems.isSystem(id) ? "com.apple.controlcenter" : id  // ControlCenter owns the system items' menus
    await applyHiding(extra: [id])
    try? await Task.sleep(for: .milliseconds(500))
    var item = await MenuBarInventory.read().items.first { $0.bundleID == id }
    if item == nil {  // allow-list change not reflected: unhide everything
      visibility.release()
      try? await Task.sleep(for: .milliseconds(600))
      item = await MenuBarInventory.read().items.first { $0.bundleID == id }
    }
    if let item { await MenuBarInventory.press(item) }
    beginLift(fallback: 15, reapplyDelay: 0.6)
  }

  private func clockClicked() async {
    guard visibility.isActive, !lifted, let clock else { return }
    let loc = NSEvent.mouseLocation
    let h = NSScreen.screens.first?.frame.height ?? 0
    guard clock.frame.insetBy(dx: -2, dy: -2).contains(CGPoint(x: loc.x, y: h - loc.y)) else { return }
    lifted = true
    liftBundle = "com.apple.notificationcenterui"
    visibility.release()
    try? await Task.sleep(for: .milliseconds(300))
    // AXPress on the clock is ignored; a plain synthetic click opens Notification Center.
    await MenuBarInventory.click(at: CGPoint(x: clock.frame.midX, y: clock.frame.midY))
    try? await Task.sleep(for: .milliseconds(400))  // don't let our own click count as an outside click
    beginLift(fallback: 30, reapplyDelay: 1.0)
  }

  private func beginLift(fallback: Double, reapplyDelay: Double) {
    stopLiftWatch()
    liftMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
      Task { @MainActor in
        guard let self, !self.clickIsInLiftedApp() else { return }
        self.scheduleEndLift(after: reapplyDelay)
      }
    }
    scheduleEndLift(after: fallback)
  }

  /// True if the topmost on-screen window under the pointer belongs to the app we lifted for.
  private func clickIsInLiftedApp() -> Bool {
    let loc = NSEvent.mouseLocation
    let p = CGPoint(x: loc.x, y: (NSScreen.screens.first?.frame.height ?? 0) - loc.y)
    guard let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return false }
    for w in list {
      guard let b = w[kCGWindowBounds as String] as? [String: Any], let r = CGRect(dictionaryRepresentation: b as CFDictionary),
        r.contains(p), r.width < (NSScreen.screens.first?.frame.width ?? 0) - 1,  // full-screen overlays (Notification Center's dismiss layer) don't count
        (w[kCGWindowAlpha as String] as? Double ?? 1) > 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t else { continue }
      return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == liftBundle
    }
    return false
  }

  private func scheduleEndLift(after seconds: Double) {
    liftTask?.cancel()
    liftTask = Task {
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { await endLift(reapply: true) }
    }
  }

  private func stopLiftWatch() {
    liftTask?.cancel()
    if let m = liftMonitor { NSEvent.removeMonitor(m) }
    liftMonitor = nil
  }

  private func endLift(reapply: Bool) async {
    guard lifted else { return }
    stopLiftWatch()
    lifted = false
    if reapply { await applyHiding() }
  }
}
