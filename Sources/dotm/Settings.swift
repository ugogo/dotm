import Foundation

/// Plain string arrays in UserDefaults.
enum Settings {
  static var order: [String] {
    get { UserDefaults.standard.stringArray(forKey: "order") ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: "order") }
  }
  static var hidden: [String] {
    get { UserDefaults.standard.stringArray(forKey: "hidden") ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: "hidden") }
  }
  static var permissionsDismissed: Bool {
    get { UserDefaults.standard.bool(forKey: "permissionsDismissed") }
    set { UserDefaults.standard.set(newValue, forKey: "permissionsDismissed") }
  }
}
