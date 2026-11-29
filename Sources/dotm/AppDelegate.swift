import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  let controller = Controller()
  private var statusItem: NSStatusItem!
  private var panel: NSPanel?
  private var arranger: NSWindow?
  private var permissions: NSWindow?
  private var panelMonitor: Any?

  func applicationDidFinishLaunching(_ n: Notification) {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let b = statusItem.button {
      b.image = NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: "dotm")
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
    if NSApp.currentEvent?.type == .rightMouseUp { closePanel(); showArranger() } else { togglePanel() }
  }

  // MARK: windows

  private func window(_ size: NSSize, title: String, content: some View) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = title
    w.contentView = NSHostingView(rootView: content)
    w.isReleasedWhenClosed = false
    w.center()
    NSApp.activate()
    w.makeKeyAndOrderFront(nil)
    return w
  }

  private func showArranger() {
    controller.requestSync(after: 0)
    if let a = arranger { NSApp.activate(); a.makeKeyAndOrderFront(nil); return }
    arranger = window(NSSize(width: 340, height: 400), title: "dotm", content: ArrangerView(c: controller))
  }

  private func showPermissions() {
    permissions = window(NSSize(width: 380, height: 200), title: "dotm permissions", content: PermissionView { [weak self] in
      Settings.permissionsDismissed = true
      self?.permissions?.close()
    })
  }

  // MARK: hidden panel

  private func togglePanel() {
    if panel != nil { closePanel(); return }
    let host = NSHostingView(rootView: PanelView(c: controller) { [weak self] id in
      self?.closePanel()
      Task { await self?.controller.openHidden(id) }
    })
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
    panel?.close()
    panel = nil
    if let m = panelMonitor { NSEvent.removeMonitor(m) }
    panelMonitor = nil
  }
}
