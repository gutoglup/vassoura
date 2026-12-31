import AppIntents
import Dependencies
import Foundation
import RulesKit
import ScanKit
import Sharing

// The actions in Shortcuts, Spotlight and Siri. None of them cleans or selects
// anything: a cleanup is reviewed in the app. See `ShortcutCatalog`.

/// The four actions, for the tests.
public enum ShortcutCatalog {
  public static let actionNames = [
    "GetFreeSpaceIntent", "GetSweepableIntent", "ScanAgainIntent", "OpenSweepIntent",
  ]
}

public struct GetFreeSpaceIntent: AppIntent {
  public static let title: LocalizedStringResource = "shortcuts.action.freeSpace"
  public static let openAppWhenRun = false
  @Dependencies.Dependency(\.volume) var volume

  public init() {}

  public func perform() async throws -> some IntentResult & ProvidesDialog {
    guard let bytes = volume.freeBytes(HomeFolder.real) else {
      return .result(dialog: IntentDialog(stringLiteral: String(localized: .shortcutsFreeSpaceUnavailable)))
    }
    let free = bytes.formatted(.byteCount(style: .file))
    return .result(dialog: IntentDialog(stringLiteral: String(localized: .shortcutsFreeSpaceAnswer(size: free))))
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
      text = String(localized: .shortcutsSweepNoScan)
    case let .notMeasured(totalBytes, date):
      text = String(localized: .shortcutsSweepNotMeasured(
        date: date.formatted(date: .abbreviated, time: .shortened),
        size: totalBytes.formatted(.byteCount(style: .file))
      ))
    case let .measured(sweepableBytes, date):
      text = String(localized: .shortcutsSweepAnswer(
        size: sweepableBytes.formatted(.byteCount(style: .file)),
        date: date.formatted(date: .abbreviated, time: .shortened)
      ))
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
    return .result(dialog: IntentDialog(stringLiteral: String(localized: .shortcutsScanStarted)))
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
