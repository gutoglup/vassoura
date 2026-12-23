import AppKit

/// Tells whether the owner of a folder is at work.
struct RunningApps: Sendable {
  /// The name of the app or job using what the rule covers, if any.
  var owner: @Sendable (_ ruleID: String) -> String?

  private struct Owner {
    let name: String
    var bundleIDs: [String] = []
    /// Patterns matched against the command line of running processes.
    var processes: [String] = []
  }

  private static let xcode = Owner(name: "Xcode", bundleIDs: ["com.apple.dt.Xcode"], processes: ["xcodebuild"])
  private static let simulator = Owner(name: "Simulator", bundleIDs: ["com.apple.iphonesimulator"])
  private static let runner = Owner(name: "A GitHub Actions job", processes: ["Runner\\.Worker"])

  private static func owners(of ruleID: String) -> [Owner] {
    switch ruleID.split(separator: ".").first {
    case "xcode": [xcode]
    case "simulators": [simulator, xcode]
    case "runner": [runner]
    case "gradle": [Owner(name: "Gradle", processes: ["GradleDaemon"])]
    case "android": [Owner(name: "Android Studio", bundleIDs: ["com.google.android.studio"])]
    default: []
    }
  }

  static let live = Self { ruleID in
    owners(of: ruleID).first { owner in
      owner.bundleIDs.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        || owner.processes.contains(where: isRunning)
    }?.name
  }

  private static func isRunning(_ pattern: String) -> Bool {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/pgrep")
    process.arguments = ["-f", pattern]
    process.standardOutput = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return true }
    process.waitUntilExit()
    // 1 means nothing matched. Any doubt counts as running.
    return process.terminationStatus != 1
  }
}
