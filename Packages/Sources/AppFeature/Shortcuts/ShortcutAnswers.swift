import Foundation
import ScanKit

/// What the Shortcuts actions can answer about the last scan. Built only from
/// what the app already stores.
enum SweepAnswer: Equatable {
  /// No scan has been saved yet: the answer says so, instead of zero.
  case noScan
  /// The newest scan has no measure of what can be swept yet.
  case notMeasured(totalBytes: Int64, date: Date)
  case measured(sweepableBytes: Int64, date: Date)
}

/// A request left by a Shortcuts action for the app to carry out when it opens.
/// Only ever opens a screen or starts a scan: nothing here cleans or selects.
enum ShortcutRequest: String {
  case scan
  case sweep

  /// The key in the app storage that holds the request until the app reads it.
  static let storageKey = "shortcutRequest"
}

enum ShortcutAnswers {
  /// `snapshots` are newest first, as the history keeps them.
  static func sweep(_ snapshots: [ScanSnapshot]) -> SweepAnswer {
    guard let newest = snapshots.first else { return .noScan }
    guard let sweepable = newest.sweepableBytes else {
      return .notMeasured(totalBytes: newest.totalBytes, date: newest.finishedAt)
    }
    return .measured(sweepableBytes: sweepable, date: newest.finishedAt)
  }
}
