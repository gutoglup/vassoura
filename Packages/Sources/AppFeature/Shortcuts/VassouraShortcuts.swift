import AppIntents
import Dependencies
import Foundation
import RulesKit
import ScanKit
import Sharing

// The actions in Shortcuts, Spotlight and Siri. None of them cleans or selects
// anything: a cleanup is reviewed in the app. See `ShortcutCatalog`.

/// The four actions, for the tests and for the App Shortcuts below.
public enum ShortcutCatalog {
  public static let actionNames = [
    "GetFreeSpaceIntent", "GetSweepableIntent", "ScanAgainIntent", "OpenSweepIntent",
  ]
}

/// The text of an answer, in the language of the person.
private func answer(_ key: String, _ values: CVarArg...) -> String {
  String(format: String(localized: String.LocalizationValue(key), bundle: .module), arguments: values)
}

public struct GetFreeSpaceIntent: AppIntent {
  public static let title: LocalizedStringResource = "shortcuts.action.freeSpace"
  public static let openAppWhenRun = false
  @Dependencies.Dependency(\.volume) var volume

  public init() {}

  public func perform() async throws -> some IntentResult & ProvidesDialog {
    guard let bytes = volume.freeBytes(HomeFolder.real) else {
      return .result(dialog: IntentDialog(stringLiteral: answer("shortcuts.freeSpace.unavailable")))
    }
    let free = bytes.formatted(.byteCount(style: .file))
    return .result(dialog: IntentDialog(stringLiteral: answer("shortcuts.freeSpace.answer", free)))
  }
}

public struct GetSweepableIntent: AppIntent {
  public static let title: LocalizedStringResource = "shortcuts.action.sweepable"
  public static let openAppWhenRun = false
  @Dependencies.Dependency(\.scanHistory) var scanHistory

  public init() {}

  public func perform() async throws -> some IntentResult & ProvidesDialog {
    let text: String
    switch ShortcutAnswers.sweep(try await scanHistory.snapshots()) {
    case .noScan:
      text = answer("shortcuts.sweep.noScan")
    case let .notMeasured(totalBytes, date):
      text = answer(
        "shortcuts.sweep.notMeasured",
        date.formatted(date: .abbreviated, time: .shortened),
        totalBytes.formatted(.byteCount(style: .file))
      )
    case let .measured(sweepableBytes, date):
      text = answer(
        "shortcuts.sweep.answer",
        sweepableBytes.formatted(.byteCount(style: .file)),
        date.formatted(date: .abbreviated, time: .shortened)
      )
    }
    return .result(dialog: IntentDialog(stringLiteral: text))
  }
}

/// Starts the scan in the app, which owns it and the folder access it needs.
public struct ScanAgainIntent: AppIntent {
  public static let title: LocalizedStringResource = "shortcuts.action.scan"
  public static let openAppWhenRun = true

  public init() {}

  public func perform() async throws -> some IntentResult & ProvidesDialog {
    @Shared(.appStorage(ShortcutRequest.storageKey)) var request = ""
    $request.withLock { $0 = ShortcutRequest.scan.rawValue }
    return .result(dialog: IntentDialog(stringLiteral: answer("shortcuts.scan.started")))
  }
}

public struct OpenSweepIntent: AppIntent {
  public static let title: LocalizedStringResource = "shortcuts.action.openSweep"
  public static let openAppWhenRun = true

  public init() {}

  public func perform() async throws -> some IntentResult {
    @Shared(.appStorage(ShortcutRequest.storageKey)) var request = ""
    $request.withLock { $0 = ShortcutRequest.sweep.rawValue }
    return .result()
  }
}

public struct VassouraShortcuts: AppShortcutsProvider {
  public static let shortcutTileColor: ShortcutTileColor = .blue

  public static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: GetFreeSpaceIntent(),
      phrases: ["How much free space is on \(.applicationName)?"],
      shortTitle: "shortcuts.action.freeSpace",
      systemImageName: "internaldrive"
    )
    AppShortcut(
      intent: GetSweepableIntent(),
      phrases: ["What can \(.applicationName) sweep?"],
      shortTitle: "shortcuts.action.sweepable",
      systemImageName: "broom"
    )
    AppShortcut(
      intent: ScanAgainIntent(),
      phrases: ["Scan again with \(.applicationName)"],
      shortTitle: "shortcuts.action.scan",
      systemImageName: "arrow.clockwise"
    )
    AppShortcut(
      intent: OpenSweepIntent(),
      phrases: ["Open Sweep in \(.applicationName)"],
      shortTitle: "shortcuts.action.openSweep",
      systemImageName: "sparkles"
    )
  }
}
