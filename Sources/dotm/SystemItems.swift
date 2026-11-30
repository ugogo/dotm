import Foundation

/// PRIVATE: the items MenuBarAgent draws itself (battery, Wi-Fi, Control Center...). Assessment mode hides them by
/// number (MenuBarClientCore's `MBSystemItemIdentifier`: 0 battery ... 8 primaryBentoBox; 2 is the clock, never hidden).
/// Their AX elements carry no name, so they are told apart by ControlCenter's saved menu bar order.
enum SystemItems {
  struct Item { let id: String; let number: Int; let pref: String; let name: String; let symbol: String }

  static let all: [Item] = [
    Item(id: "system.battery", number: 0, pref: "Battery", name: "Battery", symbol: "battery.100"),
    Item(id: "system.bluetooth", number: 1, pref: "Bluetooth", name: "Bluetooth", symbol: "dot.radiowaves.left.and.right"),
    Item(id: "system.display", number: 3, pref: "Display", name: "Display", symbol: "display"),
    Item(id: "system.keyboard", number: 4, pref: "KeyboardBrightness", name: "Keyboard Brightness", symbol: "light.max"),
    Item(id: "system.sound", number: 5, pref: "Sound", name: "Sound", symbol: "speaker.wave.2"),
    Item(id: "system.wifi", number: 6, pref: "WiFi", name: "Wi-Fi", symbol: "wifi"),
    Item(id: "system.mirroring", number: 7, pref: "ScreenMirroring", name: "Screen Mirroring", symbol: "rectangle.on.rectangle"),
    Item(id: "system.controlcenter", number: 8, pref: "BentoBox", name: "Control Center", symbol: "switch.2"),
  ]

  /// Numbers hidden by the current assertion; nil when none is held. Set by `MenuBarVisibility`.
  @MainActor static var blocked: Set<Int>?

  static func isSystem(_ id: String) -> Bool { id.hasPrefix("system.") }
  static func item(_ id: String) -> Item? { all.first { $0.id == id } }

  /// Ids for MenuBarAgent's items left to right (clock excluded), or [] if they don't line up with what prefs expect.
  static func label(_ frames: [BarItem], blocked: Set<Int>?) -> [BarItem] {
    let want = expected(prefs: prefs(), blocked: blocked)
    guard want.count == frames.count else {
      NSLog("dotm: %d system items on screen, prefs expect %d; skipping them", frames.count, want.count)
      return []
    }
    return zip(frames, want).compactMap { f, id in
      id.flatMap(item).map { BarItem(bundleID: $0.id, name: $0.name, frame: f.frame, element: f.element) }
    }
  }

  static func prefs() -> [String: Any] {
    let domain = "com.apple.controlcenter" as CFString
    CFPreferencesAppSynchronize(domain)
    return CFPreferencesCopyMultiple(nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
  }

  /// What MenuBarAgent should be drawing left to right, clock excluded: "NSStatusItem VisibleCC <name>" marks shown
  /// items, "NSStatusItem Preferred Position <name>" (distance from the right) orders them. Unknown names stay as nil
  /// so the count lines up, except under an assertion, which hides every item it doesn't number.
  static func expected(prefs: [String: Any], blocked: Set<Int>?) -> [String?] {
    let key = "NSStatusItem VisibleCC "
    let shown = prefs.compactMap { k, v -> (name: String, pos: Double)? in
      guard k.hasPrefix(key), (v as? NSNumber)?.boolValue == true else { return nil }
      let name = String(k.dropFirst(key.count))
      return (name, (prefs["NSStatusItem Preferred Position \(name)"] as? NSNumber)?.doubleValue ?? 0)
    }
    var out: [String?] = []
    // Name breaks ties (an item never moved may have no position): prefs come back in random order.
    for s in shown.sorted(by: { ($0.pos, $1.name) > ($1.pos, $0.name) }) {
      let base = String(s.name.prefix { $0 != "-" })  // "BentoBox-0" -> "BentoBox"
      if base == "Clock" { continue }
      let it = all.first { $0.pref == base }
      if let blocked, it.map({ blocked.contains($0.number) }) ?? true { continue }
      out.append(it?.id)
    }
    return out
  }
}
