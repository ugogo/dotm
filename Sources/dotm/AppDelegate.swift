import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let controller = Controller()
  private var statusItem: NSStatusItem!
  private var panel: NSPanel?
  private var arranger: NSWindow?
  private var permissions: NSWindow?
  private var panelMonitor: Any?
  private var panelClosedAt = Date.distantPast

  func applicationDidFinishLaunching(_ n: Notification) {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let b = statusItem.button {
      setMenuIcon(controller.menuIcon)
      controller.onMenuIconChange = { [weak self] in self?.setMenuIcon($0) }
      b.target = self
      b.action = #selector(clicked)
      b.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }
    if !AXIsProcessTrusted() || (!CGPreflightScreenCaptureAccess() && !Settings.permissionsDismissed) { showPermissions() }
    Task {  // one prompt at a time: Accessibility first, then Screen Recording; poll so no relaunch is needed
      if !AXIsProcessTrusted() { Permissions.requestAccessibility() }
      while !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(1)) }
      controller.start()
      if !CGPreflightScreenCaptureAccess() && !Settings.permissionsDismissed { Permissions.requestScreenRecording() }
      while !CGPreflightScreenCaptureAccess() { try? await Task.sleep(for: .seconds(2)) }
      controller.requestSync(after: 0)  // capture icons now that we may
    }
  }

  func applicationWillTerminate(_ n: Notification) { controller.stop() }

  @objc private func clicked() {
    if let b = statusItem.button {  // the bar follows the wallpaper; refresh before drawing anything that mimics it
      controller.barIsDark = b.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    if NSApp.currentEvent?.type == .rightMouseUp { closePanel(); showArranger() } else { togglePanel() }
  }

  private func setMenuIcon(_ icon: MenuIcon) {
    statusItem.button?.image = NSImage(systemSymbolName: icon.rawValue, accessibilityDescription: "dotm")
  }

  // MARK: windows

  /// A titled window sized to its SwiftUI content (the content view keeps it fitted as the content changes).
  private func window(title: String, content: some View) -> NSWindow {
    let host = NSHostingView(rootView: content)
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = title
    w.contentView = host
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.center()
    bringToFront(w)
    return w
  }

  /// The click lands in MenuBarAgent, so NSApp.activate() is refused and even orderFrontRegardless leaves the
  /// window behind the frontmost app. Float it until the user focuses it, then make it a normal window again.
  private func bringToFront(_ w: NSWindow) {
    w.level = .floating
    NSApp.activate()
    w.makeKeyAndOrderFront(nil)
    w.orderFrontRegardless()
  }

  func windowDidBecomeKey(_ n: Notification) { (n.object as? NSWindow)?.level = .normal }

  private func showArranger() {
    controller.requestSync(after: 0)
    if let a = arranger { bringToFront(a); return }
    arranger = window(title: "dotm", content: ArrangerView(c: controller))
  }

  private func showPermissions() {
    permissions = window(title: "dotm permissions", content: PermissionView { [weak self] in
      Settings.permissionsDismissed = true
      self?.permissions?.close()
    })
  }

  // MARK: hidden panel

  private func togglePanel() {
    if panel != nil { closePanel(); return }
    // On macOS 27 MenuBarAgent draws our icon, so clicking it fires the outside-click monitor first and
    // the panel is already closed by the time this runs: treat that as the toggle-off.
    if Date().timeIntervalSince(panelClosedAt) < 0.5 { return }
    let host = NSHostingView(rootView: PanelView(c: controller, onPick: { [weak self] id in
      self?.closePanel()
      Task { await self?.controller.openHidden(id) }
    }, onArrange: { [weak self] in
      self?.closePanel()
      self?.showArranger()
    }))
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.contentView = host
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.level = .statusBar
    p.isReleasedWhenClosed = false
    if let bw = statusItem.button?.window {
      let f = bw.frame
      p.setFrameOrigin(NSPoint(x: min(max(f.midX - p.frame.width / 2, 8), (bw.screen?.frame.maxX ?? 1512) - p.frame.width - 8),
        y: f.minY - p.frame.height - 4))
    }
    p.orderFrontRegardless()
    panel = p
    panelMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
      Task { @MainActor in self?.closePanel() }
    }
  }

  private func closePanel() {
    if panel != nil { panelClosedAt = Date() }
    panel?.close()
    panel = nil
    if let m = panelMonitor { NSEvent.removeMonitor(m) }
    panelMonitor = nil
  }
}
