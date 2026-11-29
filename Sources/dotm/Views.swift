import SwiftUI

struct IconView: View {
  let c: Controller
  let id: String
  var body: some View {
    let _ = c.iconRevision
    Image(nsImage: IconStore.shared.image(id)).resizable().scaledToFit().frame(maxWidth: 70, maxHeight: 22)
  }
}

struct ArrangerView: View {
  let c: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionList(c: c, title: "Visible", ids: c.visibleIDs, hidden: false)
      SectionList(c: c, title: "Hidden", ids: c.hiddenIDs, hidden: true)
      Divider()
      Toggle("Launch at login", isOn: Binding(get: { c.launchAtLogin }, set: { c.setLaunchAtLogin($0) }))
      Text("Order is left to right. Drag to rearrange or move between sections.")
        .font(.caption).foregroundStyle(.secondary)
    }
    .padding(16).frame(width: 340)
  }
}

private struct SectionList: View {
  let c: Controller
  let title: String
  let ids: [String]
  let hidden: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.headline)
      VStack(spacing: 2) {
        ForEach(ids, id: \.self) { id in
          HStack(spacing: 10) {
            IconView(c: c, id: id).frame(width: 70, alignment: .leading)
            Text(c.name(id)).foregroundStyle(c.isRunning(id) ? .primary : .secondary)
            Spacer()
          }
          .padding(.horizontal, 8).padding(.vertical, 4).contentShape(Rectangle())
          .draggable(id) { IconView(c: c, id: id).frame(width: 70, height: 22) }  // fixed preview, not a live row snapshot
          .dropDestination(for: String.self) { dropped, _ in
            guard let d = dropped.first else { return false }
            c.move(d, toHidden: hidden, before: id); return true
          }
        }
        if ids.isEmpty { Text("Drop items here").font(.caption).foregroundStyle(.secondary).padding(8) }
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
      .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
      .dropDestination(for: String.self) { dropped, _ in
        guard let d = dropped.first else { return false }
        c.move(d, toHidden: hidden, before: nil); return true
      }
    }
  }
}

struct PanelView: View {
  let c: Controller
  let onPick: (String) -> Void
  var body: some View {
    let ids = c.hiddenIDs.filter(c.isRunning)
    HStack(spacing: 10) {
      if ids.isEmpty { Text("Nothing hidden").font(.caption).foregroundStyle(.secondary) }
      ForEach(ids, id: \.self) { id in
        Button { onPick(id) } label: { IconView(c: c, id: id) }
          .buttonStyle(.plain).help(c.name(id))
      }
    }
    .padding(.horizontal, 12).padding(.vertical, 8)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
  }
}

@MainActor enum Permissions {
  /// Shows the system Accessibility prompt (also registers dotm in the list).
  static func requestAccessibility() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
  }
  static func requestScreenRecording() { _ = CGRequestScreenCaptureAccess() }
  static func relaunch() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-n", Bundle.main.bundlePath]
    try? p.run()
    NSApp.terminate(nil)
  }
}

struct PermissionView: View {
  let onDone: () -> Void
  @State private var askedScreen = false
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      let ax = AXIsProcessTrusted(), sr = CGPreflightScreenCaptureAccess()
      VStack(alignment: .leading, spacing: 14) {
        Text("dotm needs two permissions").font(.headline)
        row("Accessibility", "Read and move menu bar items", ax, true, "Privacy_Accessibility") { Permissions.requestAccessibility() }
        row("Screen Recording", "Show real icons (optional; falls back to app icons)", sr, ax, "Privacy_ScreenCapture") {
          askedScreen = true; Permissions.requestScreenRecording()
        }
        HStack {
          if askedScreen && !sr { Button("Relaunch") { Permissions.relaunch() } }
          Spacer()
          Button(ax ? "Done" : "Continue without") { onDone() }
        }
      }
      .padding(20).frame(width: 400)
    }
  }
  private func row(_ title: String, _ detail: String, _ ok: Bool, _ enabled: Bool, _ pane: String, ask: @escaping () -> Void) -> some View {
    HStack {
      Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .green : .secondary)
      VStack(alignment: .leading) { Text(title); Text(detail).font(.caption).foregroundStyle(.secondary) }
      Spacer()
      if !ok {
        Button("Grant", action: ask).disabled(!enabled)
        Button("Settings") {
          NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
        }.buttonStyle(.link)
      }
    }
  }
}
