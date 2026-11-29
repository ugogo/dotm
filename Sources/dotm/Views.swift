import SwiftUI

struct IconView: View {
  let c: Controller
  let id: String
  var body: some View {
    let _ = c.iconRevision
    Image(nsImage: IconStore.shared.image(id)).resizable().scaledToFit().frame(height: 22)  // width follows the icon
  }
}

/// Corner radii: strips and panel share one, icon slots get a smaller nested one.
private enum Radius { static let strip: CGFloat = 8, slot: CGFloat = 5 }

/// Arranger: two rows drawn like the menu bar itself, so left-to-right here is left-to-right up there.
struct ArrangerView: View {
  let c: Controller
  @State private var hovered: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Shelf(c: c, title: "Shown", ids: c.visibleIDs, hidden: false,
        empty: "Drag icons here to show them in the menu bar.", hovered: $hovered)
      Shelf(c: c, title: "Hidden", ids: c.hiddenIDs, hidden: true,
        empty: "Drag icons here to hide them.", hovered: $hovered)
      Text(caption).font(.callout).foregroundStyle(.secondary).lineLimit(1)
      Divider()
      HStack {
        Text("dotm icon")
        Spacer()
        Picker("dotm icon", selection: Binding(get: { c.menuIcon }, set: { c.menuIcon = $0 })) {
          ForEach(MenuIcon.allCases, id: \.self) { icon in
            Image(systemName: icon.rawValue).help(icon.name).tag(icon)
          }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
      }
      HStack {
        Text("Open at login")
        Spacer()
        Toggle("Open at login", isOn: Binding(get: { c.launchAtLogin }, set: { c.setLaunchAtLogin($0) }))
          .toggleStyle(.switch).labelsHidden()
      }
      HStack {
        Spacer()
        Button("Quit dotm") { NSApp.terminate(nil) }
      }
    }
    .padding(20).frame(width: 460)
  }

  private var caption: String {
    guard let id = hovered else { return "Drag icons to reorder them, or to the other row to hide or show them." }
    return c.isRunning(id) ? c.name(id) : "\(c.name(id)) (not running)"
  }
}

private struct Shelf: View {
  let c: Controller
  let title: String
  let ids: [String]
  let hidden: Bool
  let empty: String
  @Binding var hovered: String?
  @State private var shelfTargeted = false
  @State private var targetID: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 2) {
          ForEach(ids, id: \.self) { id in icon(id) }
          if ids.isEmpty { Text(empty).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 6) }
        }
        .padding(.horizontal, 6).frame(height: 40)
      }
      // The visible row hugs the right edge like menu bar items do; the hidden row reads like the panel.
      .defaultScrollAnchor(hidden ? .leading : .trailing)
      .frame(maxWidth: .infinity, alignment: hidden ? .leading : .trailing)
      .background(BarBackground(dark: c.barIsDark, hidden: hidden))
      .overlay {
        // Solid edge = on the menu bar; dashed edge = off it. Accent while a drop would land here.
        RoundedRectangle(cornerRadius: Radius.strip)
          .strokeBorder(shelfTargeted ? Color.accentColor : Color.primary.opacity(0.22),
            style: StrokeStyle(lineWidth: shelfTargeted ? 2 : 1, dash: hidden && !shelfTargeted ? [4, 3] : []))
      }
      .environment(\.colorScheme, c.barIsDark ? .dark : .light)  // after the overlay so its edge follows the bar too
      .dropDestination(for: String.self) { dropped, _ in
        guard let d = dropped.first else { return false }
        withAnimation(.snappy) { c.move(d, toHidden: hidden, before: nil) }; return true
      } isTargeted: { shelfTargeted = $0 }
    }
  }

  private func icon(_ id: String) -> some View {
    IconView(c: c, id: id)
      .frame(minWidth: 26).padding(.horizontal, 4).frame(height: 30)
      .background(RoundedRectangle(cornerRadius: Radius.slot).fill(Color.primary.opacity(hovered == id ? 0.14 : 0)))
      .overlay(alignment: .leading) {
        if targetID == id { Capsule().fill(Color.accentColor).frame(width: 2, height: 22).offset(x: -2) }
      }
      .opacity(c.isRunning(id) ? 1 : 0.35)
      .contentShape(Rectangle())
      .help(c.isRunning(id) ? c.name(id) : "\(c.name(id)) (not running)")
      .accessibilityLabel(c.name(id))
      .contextMenu {
        Button(hidden ? "Show in menu bar" : "Hide") { withAnimation(.snappy) { c.move(id, toHidden: !hidden, before: nil) } }
      }
      .onHover { inside in
        if inside { hovered = id } else if hovered == id { hovered = nil }
      }
      .draggable(id) { IconView(c: c, id: id) }  // fixed preview, not a live snapshot
      .dropDestination(for: String.self) { dropped, _ in
        guard let d = dropped.first else { return false }
        withAnimation(.snappy) { c.move(d, toHidden: hidden, before: id) }; return true
      } isTargeted: { on in
        if on { targetID = id } else if targetID == id { targetID = nil }
      }
  }
}

/// A strip of menu bar, dark or light like the real one so captured glyphs keep their contrast.
/// The hidden row has no fill: only its dashed edge, since it is off the bar.
private struct BarBackground: View {
  let dark: Bool
  let hidden: Bool
  var body: some View {
    RoundedRectangle(cornerRadius: Radius.strip)
      .fill(hidden ? Color.clear : dark ? Color(white: 0.06) : Color(white: 0.97))
  }
}

struct PanelView: View {
  let c: Controller
  let onPick: (String) -> Void
  let onArrange: () -> Void
  @State private var hovered: String?
  var body: some View {
    let ids = c.hiddenIDs.filter(c.isRunning)
    HStack(spacing: 2) {
      if ids.isEmpty {
        Text(c.hiddenIDs.isEmpty ? "Nothing hidden yet" : "Hidden apps aren't running")
          .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 6)
      }
      ForEach(ids, id: \.self) { id in
        slot(id: id, help: c.name(id), action: { onPick(id) }) { IconView(c: c, id: id).frame(minWidth: 26) }
      }
      Divider().frame(height: 18).padding(.horizontal, 2)
      slot(id: "", help: "Arrange menu bar icons", action: onArrange) {
        Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary).frame(width: 22)
      }
    }
    .padding(4)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.strip))
    .environment(\.colorScheme, c.barIsDark ? .dark : .light)
  }

  private func slot(id: String, help: String, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
    Button(action: action) {
      label()
        .padding(.horizontal, 4).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: Radius.slot).fill(Color.primary.opacity(hovered == id ? 0.14 : 0)))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain).help(help).accessibilityLabel(help)
    .onHover { inside in
      if inside { hovered = id } else if hovered == id { hovered = nil }
    }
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
