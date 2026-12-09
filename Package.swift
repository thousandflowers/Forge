// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "Forge",
  platforms: [
    .macOS(.v13)  // Ventura
  ],
  products: [
    .executable(
      name: "Forge",
      targets: ["Forge"]
    )
  ],
  dependencies: [
    // Apple's own parser. It generates the help and the shell completions,
    // which is most of what a CLI needs, and it is a compile-time dependency:
    // nothing extra to install to run Forge.
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
    // What brings a new Forge to an app that is already installed. A framework
    // the app carries: Scripts/build_app.sh puts it in Contents/Frameworks.
    .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
  ],
  targets: [
    .executableTarget(
      name: "Forge",
      dependencies: [
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
        .product(name: "Sparkle", package: "Sparkle"),
      ]
    ),
    .testTarget(
      name: "ForgeTests",
      dependencies: ["Forge"]
    )
  ]
)
