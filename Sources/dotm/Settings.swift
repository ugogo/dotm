import Foundation

/// The three glyphs dotm's own menu bar icon can use (SF Symbols).
enum MenuIcon: String, CaseIterable {
  case dots = "ellipsis", filter = "line.3.horizontal.decrease", bar = "menubar.rectangle"
  var name: String {
    switch self { case .dots: "Dots"; case .filter: "Filter"; case .bar: "Bar" }
  }
}

/// Plain values in UserDefaults.
enum Settings {
  static var order: [String] {
    get { UserDefaults.standard.stringArray(forKey: "order") ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: "order") }
  }
  static var hidden: [String] {
    get { UserDefaults.standard.stringArray(forKey: "hidden") ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: "hidden") }
  }
  static var menuIcon: MenuIcon {
    get { UserDefaults.standard.string(forKey: "menuIcon").flatMap(MenuIcon.init) ?? .filter }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "menuIcon") }
  }
  static var permissionsDismissed: Bool {
    get { UserDefaults.standard.bool(forKey: "permissionsDismissed") }
    set { UserDefaults.standard.set(newValue, forKey: "permissionsDismissed") }
  }
}
