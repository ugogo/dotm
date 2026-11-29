// Spike: list menu bar items via Accessibility (each app's AXExtrasMenuBar children).
// Usage: swift list.swift
import AppKit

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
  var v: AnyObject?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}
func point(_ e: AXUIElement, _ a: String) -> CGPoint {
  var p = CGPoint.zero; if let v = attr(e, a) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; return p
}
func size(_ e: AXUIElement, _ a: String) -> CGSize {
  var s = CGSize.zero; if let v = attr(e, a) { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return s
}

var rows: [(CGFloat, String)] = []
for app in NSWorkspace.shared.runningApplications {
  let el = AXUIElementCreateApplication(app.processIdentifier)
  AXUIElementSetMessagingTimeout(el, 0.25)
  guard let bar = attr(el, "AXExtrasMenuBar"), let kids = attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { continue }
  for k in kids {
    let p = point(k, kAXPositionAttribute), s = size(k, kAXSizeAttribute)
    let id = attr(k, "AXIdentifier") as? String ?? "-"
    let label = (attr(k, kAXTitleAttribute) as? String).flatMap { $0.isEmpty ? nil : $0 } ?? attr(k, kAXDescriptionAttribute) as? String ?? ""
    rows.append((p.x, String(format: "x=%5.0f w=%3.0f  %-38@ %-40@ %@", p.x, s.width, (app.bundleIdentifier ?? "?") as NSString, id as NSString, label)))
  }
}
rows.sorted { $0.0 < $1.0 }.forEach { print($0.1) }
print("\(rows.count) items")
