// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "dotm",
  platforms: [.macOS("27.0")],
  targets: [.executableTarget(name: "dotm", path: "Sources/dotm")]
)
