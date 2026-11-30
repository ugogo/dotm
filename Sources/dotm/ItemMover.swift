import AppKit

/// Moves menu bar items with synthetic Cmd-drags (needs Accessibility).
@MainActor
enum ItemMover {
  /// Performs the Cmd-drags that bring the on-screen order of `desired` items into line.
  /// Returns true if any drag was made. Positions are re-read before every drag.
  static func reorder(desired: [String]) async -> Bool {
    func present() async -> [BarItem] { await MenuBarInventory.read().items.filter { desired.contains($0.bundleID) } }
    let now = await present().map(\.bundleID)
    let want = desired.filter(now.contains)
    let moves = Logic.plan(current: now, desired: want)
    guard !moves.isEmpty else { return false }
    for _ in 0..<20 where NSEvent.pressedMouseButtons != 0 { try? await Task.sleep(for: .milliseconds(100)) }
    guard NSEvent.pressedMouseButtons == 0 else { return false }
    for m in moves {
      let items = await present()
      guard let src = items.first(where: { $0.bundleID == m.src }), let dst = items.first(where: { $0.bundleID == m.dst }) else { continue }
      await drag(src, leftOf: dst)
    }
    return true
  }

  private static func drag(_ src: BarItem, leftOf dst: BarItem) async {
    let from = CGPoint(x: src.frame.midX, y: src.frame.midY)
    // Moving right: stop just short of dst so it stays on our right; moving left: land on its left edge.
    let toX = src.frame.minX < dst.frame.minX ? dst.frame.minX - 2 : dst.frame.minX + 2
    let to = CGPoint(x: toX, y: from.y)
    let saved = CGEvent(source: nil)?.location ?? from
    func post(_ t: CGEventType, _ p: CGPoint) async {
      let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)
      e?.flags = .maskCommand
      e?.post(tap: .cghidEventTap)
      try? await Task.sleep(for: .milliseconds(30))
    }
    await post(.mouseMoved, from)
    await post(.leftMouseDown, from)
    for i in 1...10 {
      let t = CGFloat(i) / 10
      await post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y))
    }
    await post(.leftMouseUp, to)
    CGWarpMouseCursorPosition(saved)
    try? await Task.sleep(for: .milliseconds(400))
  }
}
