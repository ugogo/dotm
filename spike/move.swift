// Spike: move one menu bar item left of another with a synthetic Cmd-drag.
// Usage: swift move.swift <sourceBundleID> <targetBundleID>
import AppKit

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
  var v: AnyObject?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}
func frame(of bundle: String) -> CGRect? {
  for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == bundle {
    let el = AXUIElementCreateApplication(app.processIdentifier)
    guard let bar = attr(el, "AXExtrasMenuBar"), let k = (attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first else { continue }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(attr(k, kAXPositionAttribute) as! AXValue, .cgPoint, &p)
    AXValueGetValue(attr(k, kAXSizeAttribute) as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
  }
  return nil
}

let a = CommandLine.arguments
guard a.count == 3, let src = frame(of: a[1]), let dst = frame(of: a[2]) else { print("item not found"); exit(1) }
let from = CGPoint(x: src.midX, y: src.midY), to = CGPoint(x: dst.minX + 2, y: dst.midY)
let saved = CGEvent(source: nil)!.location
func post(_ t: CGEventType, _ p: CGPoint) {
  let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
  e.flags = .maskCommand; e.post(tap: .cghidEventTap); usleep(30_000)
}
print("before:", src.minX, "target:", dst.minX)
post(.mouseMoved, from); post(.leftMouseDown, from)
for i in 1...10 { let t = CGFloat(i) / 10; post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y)) }
post(.leftMouseUp, to)
CGWarpMouseCursorPosition(saved)
usleep(500_000)
print("after:", frame(of: a[1])!.minX, "target now:", frame(of: a[2])!.minX)
