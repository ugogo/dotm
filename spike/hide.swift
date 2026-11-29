// Spike: hide every third-party menu bar app except `allowed` for N seconds via MenuBarClientCore.
// Keeps system items 0..<64 (clock, wifi, battery, Control Center...) visible, per Hidden Bar.
// Usage: swift hide.swift <seconds> [allowedBundleID ...]
import AppKit
import ObjectiveC

typealias InitFn = @convention(c) (AnyObject, Selector, NSArray, NSArray) -> AnyObject?
typealias ActivateFn = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (NSError?) -> Void) -> Void

guard dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW) != nil,
      let confCls = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
      let assertCls = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type else { fatalError("framework unavailable") }

let args = CommandLine.arguments
let seconds = Double(args.count > 1 ? args[1] : "5") ?? 5
let allowed = Array(args.dropFirst(2))

let initSel = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
let actSel = NSSelectorFromString("activateWithConfiguration:completionHandler:")
let conf = unsafeBitCast(class_getMethodImplementation(confCls, initSel), to: InitFn.self)(confCls.perform(NSSelectorFromString("alloc")).takeUnretainedValue(), initSel, (0..<64).map { $0 as NSNumber } as NSArray, allowed as NSArray)!
let assertion = assertCls.init()
unsafeBitCast(class_getMethodImplementation(assertCls, actSel), to: ActivateFn.self)(assertion, actSel, conf) { err in
  print("activate:", err.map { "\($0)" } ?? "ok", "allowed:", allowed)
}
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
  assertion.perform(NSSelectorFromString("invalidate")); print("invalidated"); exit(0)
}
RunLoop.main.run()
