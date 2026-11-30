import Foundation
import CoreGraphics

struct Move: Equatable { let src: String; let dst: String }  // put `src` immediately left of `dst`

/// Pure logic, covered by `dotm --selfcheck`.
enum Logic {
  /// Moves turning `current` into `desired` (same set), each "put src just left of dst".
  /// Walks desired right to left so each placement keeps the already-chained tail intact.
  static func plan(current: [String], desired: [String]) -> [Move] {
    var cur = current, moves: [Move] = []
    guard desired.count > 1 else { return [] }
    for i in stride(from: desired.count - 2, through: 0, by: -1) {
      let s = desired[i], d = desired[i + 1]
      guard let si = cur.firstIndex(of: s), let di = cur.firstIndex(of: d), si + 1 != di else { continue }
      cur.remove(at: si)
      cur.insert(s, at: cur.firstIndex(of: d)!)
      moves.append(Move(src: s, dst: d))
    }
    return moves
  }

  /// Adds never-seen ids (in `seen`, on-screen order) to `order`, each right after the id before it on screen.
  static func merge(order: [String], seen: [String]) -> [String] {
    var out = order
    for (i, id) in seen.enumerated() where !out.contains(id) {
      let at = i > 0 ? (out.firstIndex(of: seen[i - 1]).map { $0 + 1 } ?? out.count) : 0
      out.insert(id, at: at)
    }
    return out
  }

  /// Moves the ids dotm doesn't reorder after the others, in their on-screen order (unseen ones keep their place
  /// among them). shortcut: assumes Apple's items sit right of every app's, as macOS places them; an app ⌘-dragged
  /// among them shows a slot off in the arranger.
  static func pinFixed(order: [String], seen: [String], fixed: (String) -> Bool) -> [String] {
    let onScreen = seen.filter(fixed)
    return order.filter { !fixed($0) } + order.filter { fixed($0) && !onScreen.contains($0) } + onScreen
  }

  static func selfCheck() {
    func check(_ ok: Bool, _ msg: String) { if !ok { fatalError("selfcheck failed: \(msg)") } }
    for n in 0...8 {
      for _ in 0..<200 {
        let a = (0..<n).map(String.init), cur = a.shuffled(), want = a.shuffled()
        var sim = cur
        for m in plan(current: cur, desired: want) {
          sim.remove(at: sim.firstIndex(of: m.src)!)
          sim.insert(m.src, at: sim.firstIndex(of: m.dst)!)
        }
        check(sim == want, "plan \(cur) -> \(want) gave \(sim)")
      }
    }
    check(plan(current: ["a", "b", "c"], desired: ["a", "b", "c"]).isEmpty, "no-op plan")
    check(merge(order: [], seen: ["a", "b"]) == ["a", "b"], "merge initial")
    check(merge(order: ["a", "c"], seen: ["a", "b", "c"]) == ["a", "b", "c"], "merge middle")
    check(merge(order: ["b"], seen: ["a", "b"]) == ["a", "b"], "merge front")
    let isFixed = { (id: String) in id.hasPrefix("x.") }
    check(pinFixed(order: ["x.b", "a", "x.a", "b", "x.c"], seen: ["b", "x.a", "a", "x.b"], fixed: isFixed)
      == ["a", "b", "x.c", "x.a", "x.b"], "pinFixed")
    let prefs: [String: Any] = [
      "NSStatusItem VisibleCC WiFi": 1, "NSStatusItem Preferred Position WiFi": 293,
      "NSStatusItem VisibleCC Battery": 1, "NSStatusItem Preferred Position Battery": 185,
      "NSStatusItem VisibleCC BentoBox-0": 1, "NSStatusItem Preferred Position BentoBox-0": 143,
      "NSStatusItem VisibleCC Clock": 1, "NSStatusItem VisibleCC Sound": 0,
      "NSStatusItem VisibleCC FocusModes": 1, "NSStatusItem Preferred Position FocusModes": 250,
    ]
    check(SystemItems.expected(prefs: prefs, blocked: nil) == ["system.wifi", nil, "system.battery", "system.controlcenter"], "system order")
    check(SystemItems.expected(prefs: prefs, blocked: [0]) == ["system.wifi", "system.controlcenter"], "system order while hiding")
    let unmoved: [String: Any] = ["NSStatusItem VisibleCC Sound": 1, "NSStatusItem VisibleCC Bluetooth": 1]
    check(SystemItems.expected(prefs: unmoved, blocked: nil) == ["system.bluetooth", "system.sound"], "system order without positions")
    func image(_ alpha: CGFloat) -> CGImage {
      let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.setFillColor(CGColor(gray: 1, alpha: alpha)); ctx.fill(CGRect(x: 1, y: 1, width: 1, height: 1))
      return ctx.makeImage()!
    }
    check(IconStore.isBlank(image(0)) && !IconStore.isBlank(image(1)), "isBlank")
    print("selfcheck ok")
  }
}
