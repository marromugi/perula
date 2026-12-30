// swift-tools-version: 6.2
import PackageDescription

let concurrency: [SwiftSetting] = [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]
let mainActor: [SwiftSetting] = concurrency + [.defaultIsolation(MainActor.self)]
let runtime: Target.Dependency = .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")

let package = Package(
  name: "Assistant",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "Assistant", targets: ["Assistant"]),
    .library(name: "PhoneLog", targets: ["PhoneLog"]),
    .library(name: "Together", targets: ["Together"]),
    .library(name: "Cards", targets: ["Cards"]),
    .library(name: "Vault", targets: ["Vault"]),
    .library(name: "Kept", targets: ["Kept"]),
    .library(name: "Posters", targets: ["Posters"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-openapi-runtime", exact: "1.13.4"),
    .package(url: "https://github.com/apple/swift-openapi-urlsession", exact: "1.4.0"),
    .package(url: "https://github.com/apple/swift-http-types", from: "1.0.0"),
    // CryptoKit under another name, where the tests run without Apple's. No build for the iPhone takes it in.
    .package(url: "https://github.com/apple/swift-crypto", from: "4.0.0"),
  ],
  targets: [
    .target(name: "ServerAPI", dependencies: [runtime], swiftSettings: concurrency),
    .target(
      name: "Assistant",
      dependencies: [
        "ServerAPI", runtime,
        .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
        .product(name: "HTTPTypes", package: "swift-http-types"),
      ],
      swiftSettings: mainActor),
    // What two iPhones do to share without the server being able to read it.
    .target(
      name: "Together",
      dependencies: [
        .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))
      ], swiftSettings: concurrency),
    .testTarget(name: "TogetherTests", dependencies: ["Together"], swiftSettings: concurrency),
    // Everything the person keeps, in one form. The agent is told it so.
    .target(name: "Cards", dependencies: ["Together"], swiftSettings: concurrency),
    .testTarget(
      name: "CardsTests", dependencies: ["Cards", "Together"], swiftSettings: concurrency),
    // The picture behind a pocket, as pixels. Nothing shows it yet.
    .target(name: "Posters", swiftSettings: concurrency),
    .testTarget(name: "PostersTests", dependencies: ["Posters"], swiftSettings: concurrency),
    // SQLite by its own name, where the tests run without Apple's. The image has the library and no headers.
    .target(
      name: "CSQLite",
      linkerSettings: [.linkedLibrary(":libsqlite3.so.0", .when(platforms: [.linux]))]),
    // Where the cards are written down on the iPhone.
    .target(
      name: "Vault",
      dependencies: [
        "Cards", "Together", .target(name: "CSQLite", condition: .when(platforms: [.linux])),
      ],
      swiftSettings: concurrency),
    .testTarget(
      name: "VaultTests", dependencies: ["Cards", "Together", "Vault"], swiftSettings: concurrency),
    // What the iPhone keeps, in the form it is written down.
    .target(
      name: "Kept", dependencies: ["Assistant", "Cards", "Together", "Vault"],
      swiftSettings: mainActor),
    .testTarget(
      name: "KeptTests", dependencies: ["Cards", "Kept", "Vault"], resources: [.copy("Files")],
      swiftSettings: mainActor),
    // Only the TestFlight build takes this in.
    .target(
      name: "PhoneLog",
      dependencies: [
        "Assistant", "ServerAPI", runtime,
        .product(name: "HTTPTypes", package: "swift-http-types"),
      ],
      swiftSettings: concurrency),
    .testTarget(
      name: "AssistantTests",
      dependencies: [
        "Assistant", "PhoneLog", "ServerAPI", runtime,
        .product(name: "HTTPTypes", package: "swift-http-types"),
      ], swiftSettings: mainActor),
  ]
)
