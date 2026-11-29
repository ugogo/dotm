import AppKit
import ObjectiveC

/// PRIVATE API (MenuBarClientCore assessment mode): only the listed apps stay in the menu bar.
/// Hiding lasts until `release()` or process exit. Isolated here so a macOS update breaks one file.
@MainActor
final class MenuBarVisibility {
  private typealias InitFn = @convention(c) (AnyObject, Selector, NSArray, NSArray) -> AnyObject?
  private typealias ActivateFn = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) @Sendable (NSError?) -> Void) -> Void

  private var assertion: NSObject?
  private var allowed: [String] = []
  var isActive: Bool { assertion != nil }

  /// Replaces any current restriction with one allowing `bundles` (plus all system items 0..<64).
  /// No-op when that exact list is already held: swapping assertions can flash hidden items.
  func show(allowing bundles: [String]) async {
    guard assertion == nil || bundles != allowed else { return }
    guard dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW) != nil,
      let confCls = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
      let assertCls = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type
    else { NSLog("dotm: MenuBarClientCore unavailable"); return }
    let initSel = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    let actSel = NSSelectorFromString("activateWithConfiguration:completionHandler:")
    guard let conf = unsafeBitCast(class_getMethodImplementation(confCls, initSel), to: InitFn.self)(
      confCls.perform(NSSelectorFromString("alloc")).takeUnretainedValue(), initSel,
      (0..<64).map { $0 as NSNumber } as NSArray, bundles as NSArray)
    else { return }
    let new = assertCls.init()
    let activate = unsafeBitCast(class_getMethodImplementation(assertCls, actSel), to: ActivateFn.self)
    let error: String? = await withCheckedContinuation { cont in
      activate(new, actSel, conf) { cont.resume(returning: $0.map { "\($0)" }) }  // called off the main thread
    }
    if let error { NSLog("dotm: activate failed: %@", error); return }
    let old = assertion
    assertion = new
    allowed = bundles
    old?.perform(NSSelectorFromString("invalidate"))
  }

  func release() {
    assertion?.perform(NSSelectorFromString("invalidate"))
    assertion = nil
  }
}
