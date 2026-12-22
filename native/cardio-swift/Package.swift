// swift-tools-version: 6.1

import Foundation
import PackageDescription

let package = Package(
  name: "cardio-swift", platforms: [.macOS(.v15)],
  products: [
    .library(name: "CardioCore", targets: ["CardioCore"]),
    .executable(name: "cardio-swift", targets: ["Cardio"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
  ],
  targets: [
    .target(name: "ContactsInterop", linkerSettings: [.linkedFramework("AddressBook")]),
    .target(name: "CardioCore", dependencies: ["ContactsInterop"]),
    .target(
      name: "CardioCLI",
      dependencies: [
        "CardioCore", .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ]),
    .executableTarget(
      name: "Cardio", dependencies: ["CardioCLI", "CardioCore"],
      linkerSettings: [
        .unsafeFlags([
          "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker",
          URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
            "Info.plist"
          ).path,
        ])
      ]),
    .target(name: "Fixtures", dependencies: ["CardioCore"]),
    .executableTarget(name: "FixtureCLI", dependencies: ["CardioCLI", "CardioCore", "Fixtures"]),
    .testTarget(name: "CardioTests", dependencies: ["CardioCore", "Fixtures", "CardioCLI"]),
  ])
