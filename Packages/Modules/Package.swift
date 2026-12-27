// swift-tools-version: 6.2
import PackageDescription

let concurrency: [SwiftSetting] = [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]
let mainActor: [SwiftSetting] = concurrency + [.defaultIsolation(MainActor.self)]

let package = Package(
  name: "Modules",
  defaultLocalization: "en",
  platforms: [.iOS(.v26)],
  products: [
    .library(name: "Features", targets: ["Features"]),
    .library(name: "PhoneLogScreens", targets: ["PhoneLogScreens"]),
  ],
  dependencies: [.package(path: "../Assistant")],
  targets: [
    .target(
      name: "Features",
      dependencies: [.product(name: "Assistant", package: "Assistant")],
      resources: [.process("Resources/Localizable.xcstrings")],
      swiftSettings: mainActor),
    // Only the TestFlight build takes this in.
    .target(
      name: "PhoneLogScreens",
      dependencies: [.product(name: "PhoneLog", package: "Assistant")],
      resources: [.process("Resources/Localizable.xcstrings")],
      swiftSettings: mainActor),
  ]
)
