import AppKit

/// Tells whether the owner of a folder is at work.
struct RunningApps: Sendable {
  /// The name of the app or job using what the rule covers, if any. Pass an
  /// empty rule for a folder no rule knows.
  var owner: @Sendable (_ ruleID: String) -> String?

  private struct Owner {
    let name: String
    var bundleIDs: [String] = []
    /// Patterns matched against the command line of running processes.
    var processes: [String] = []
  }

  private static let xcode = Owner(name: "Xcode", bundleIDs: ["com.apple.dt.Xcode"], processes: ["xcodebuild"])
  private static let swiftPM = Owner(
    name: "Swift Package Manager", processes: ["swift-(build|test|run|package)|swift (build|test|run|package)"]
  )
  private static let simulator = Owner(name: "Simulator", bundleIDs: ["com.apple.iphonesimulator"])
  private static let runner = Owner(
    name: String(localized: .cleanBlockingOwnerRunnerJob), processes: ["Runner\\.Worker"]
  )

  /// By the first part of the rule's ID.
  private static let owners: [Substring: [Owner]] = [
    "xcode": [xcode],
    "swiftpm": [swiftPM],
    "simulators": [simulator, xcode],
    "nextjs": [Owner(name: "Next.js", processes: ["next (build|dev|start)"])],
    "cocoapods": [Owner(name: "CocoaPods", processes: ["pod (install|update) "])],
    "python": [Owner(name: "Python", processes: ["(uv|poetry|pipenv|pdm) (pip )?(install|sync|add|lock|run) "])],
    "gradle": [Owner(name: "Gradle", processes: ["GradleDaemon"])],
    "android": [Owner(name: "Android Studio", bundleIDs: ["com.google.android.studio"])],
    "vscode": [Owner(name: "VS Code", bundleIDs: ["com.microsoft.VSCode"])],
    "go": [Owner(name: "Go", processes: ["gopls", "go (build|test|run|install|get|mod) "])],
    "pip": [Owner(name: "pip", processes: ["pip3? (install|download) "])],
    "uv": [Owner(name: "uv", processes: ["uv (pip|sync|add|run|lock) "])],
    "ollama": [Owner(name: "Ollama", processes: ["ollama (serve|runner)"])],
  ]

  private static func owners(of ruleID: String) -> [Owner] {
    ruleID.split(separator: ".").first.flatMap { owners[$0] } ?? []
  }

  static let live = live(processes: .live)

  static func live(processes: ProcessList) -> Self {
    Self { ruleID in
      // A job may be using any cache of any language, so it holds back everything.
      (owners(of: ruleID) + [runner]).first { owner in
        owner.bundleIDs.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
          || owner.processes.contains(where: processes.isRunning)
      }?.name
    }
  }
}
