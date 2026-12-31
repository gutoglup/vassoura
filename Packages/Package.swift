// swift-tools-version: 6.2

import PackageDescription

// One local package, many independent modules.
//
// Dependency rule: features depend on kits; kits never depend on features
// or on SwiftUI. Only DesignSystem and the *Feature modules import SwiftUI.
let package = Package(
  name: "VassouraKit",
  defaultLocalization: "en",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "AlertKit", targets: ["AlertKit"]),
    .library(name: "AppFeature", targets: ["AppFeature"]),
    .library(name: "AutomationKit", targets: ["AutomationKit"]),
    .library(name: "DesignSystem", targets: ["DesignSystem"]),
    .library(name: "DiskAccessKit", targets: ["DiskAccessKit"]),
    .library(name: "FolderAccessKit", targets: ["FolderAccessKit"]),
    .library(name: "ScanKit", targets: ["ScanKit"]),
    .library(name: "RulesKit", targets: ["RulesKit"]),
    .library(name: "ClassifierKit", targets: ["ClassifierKit"]),
    .library(name: "SecretsKit", targets: ["SecretsKit"]),
    .library(name: "CleanKit", targets: ["CleanKit"]),
    .library(name: "RunnerKit", targets: ["RunnerKit"]),
    .library(name: "UpdateKit", targets: ["UpdateKit"]),
    .library(name: "CommandKit", targets: ["CommandKit"]),
    .executable(name: "vassoura", targets: ["VassouraCLI"]),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-composable-architecture", from: "1.27.0"),
    .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.0"),
    // The official binary build of lottie-ios, pinned: it plays the broom animations.
    .package(url: "https://github.com/airbnb/lottie-spm", exact: "4.6.1"),
    // Sparkle 2, for the direct download only: no App Store target depends on UpdateKit.
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2"),
  ],
  targets: [
    // MARK: Features (SwiftUI + TCA)

    .target(
      name: "AppFeature",
      dependencies: [
        "LogKit",
        "AlertKit",
        "AutomationKit",
        "ClassifierKit",
        "CleanKit",
        "DesignSystem",
        "DiskAccessKit",
        "FolderAccessKit",
        "RulesKit",
        "RunnerKit",
        "ScanKit",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ],
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "AppFeatureTests",
      dependencies: [
        "AlertKit",
        "AppFeature",
        "AutomationKit",
        "ClassifierKit",
        "CleanKit",
        "FolderAccessKit",
        "RunnerKit",
        "SecretsKit",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),

    .target(name: "LogKit"),
    .testTarget(name: "LogKitTests", dependencies: ["LogKit"]),

    // MARK: Direct-download updates (Sparkle 2)

    .target(
      name: "UpdateKit",
      dependencies: [
        .product(name: "Sparkle", package: "Sparkle"),
      ]
    ),
    .testTarget(name: "UpdateKitTests", dependencies: ["UpdateKit"]),

    .target(
      name: "AlertKit",
      dependencies: [
        "LogKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),

    // MARK: UI foundation

    .target(
      name: "DesignSystem",
      dependencies: [.product(name: "Lottie", package: "lottie-spm")],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),

    // MARK: Kits (no SwiftUI)

    .target(name: "BlockingKit"),

    .target(
      name: "DiskAccessKit",
      dependencies: [
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "DiskAccessKitTests", dependencies: ["DiskAccessKit"]),

    .target(
      name: "FolderAccessKit",
      dependencies: [
        "LogKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "FolderAccessKitTests", dependencies: ["FolderAccessKit"]),

    // Placeholders for phase 1 and 2. Each one owns one part of the Mac.
    .target(
      name: "ScanKit",
      dependencies: [
        "BlockingKit",
        "LogKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "ScanKitTests", dependencies: ["ScanKit"]),
    .target(
      name: "RulesKit",
      dependencies: [
        "BlockingKit",
        "LogKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "RulesKitTests", dependencies: ["RulesKit"]),
    .target(
      name: "ClassifierKit",
      dependencies: [
        "LogKit",
        "SecretsKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "ClassifierKitTests",
      dependencies: ["ClassifierKit", "SecretsKit"],
      resources: [.process("Resources")]
    ),
    .target(
      name: "SecretsKit",
      dependencies: [
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "SecretsKitTests", dependencies: ["SecretsKit"]),
    .target(
      name: "CleanKit",
      dependencies: [
        "LogKit",
        "FolderAccessKit",
        "RulesKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),
    .testTarget(name: "CleanKitTests", dependencies: ["CleanKit", "RulesKit", "ScanKit"]),
    .target(
      name: "AutomationKit",
      dependencies: [
        "LogKit",
        "CleanKit",
        "FolderAccessKit",
        "RulesKit",
        "ScanKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      resources: [.process("Resources")]
    ),
    .target(
      name: "RunnerKit",
      dependencies: [
        "CleanKit",
        "RulesKit",
        "ScanKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "AutomationKitTests", dependencies: ["AutomationKit", "CleanKit", "RulesKit", "ScanKit"]),
    .testTarget(name: "RunnerKitTests", dependencies: ["RunnerKit"]),

    // MARK: Command line and MCP server

    .target(
      name: "CommandKit",
      dependencies: [
        "LogKit",
        "CleanKit",
        "RulesKit",
        "ScanKit",
        .product(name: "Dependencies", package: "swift-dependencies"),
      ]
    ),
    // Named apart from the app's module: the file system ignores case.
    .executableTarget(name: "VassouraCLI", dependencies: ["CommandKit"]),
    // Depends on the executable so that CI builds it too.
    .testTarget(
      name: "CommandKitTests",
      dependencies: ["CommandKit", "VassouraCLI", "CleanKit", "RulesKit", "ScanKit"]
    ),
  ]
)
