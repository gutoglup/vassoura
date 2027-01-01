import Foundation

/// What the widget shows: numbers and dates only, never a folder or file name.
/// The app writes it after each measure and the widget extension reads the same
/// file from the App Group. The widget keeps its own copy of these fields: change both together.
public struct WidgetSummary: Codable, Equatable, Sendable {
  /// Free space on the startup disk, in bytes.
  public var freeBytes: Int64
  /// What can be swept, in bytes, or `nil` when the last scan was not measured.
  public var sweepableBytes: Int64?
  /// When the measure was taken, so that an old number is shown as old.
  public var scanDate: Date?
  /// The low space limit the person chose, in GB, or zero when the alert is off.
  public var limitGB: Int

  public init(freeBytes: Int64, sweepableBytes: Int64?, scanDate: Date?, limitGB: Int = 0) {
    self.freeBytes = freeBytes
    self.sweepableBytes = sweepableBytes
    self.scanDate = scanDate
    self.limitGB = limitGB
  }
}

extension WidgetSummary {
  /// After a measure: the same figures as the history, and the date they were taken.
  public static func measured(freeBytes: Int64, sweepableBytes: Int64, scanDate: Date, limitGB: Int) -> WidgetSummary {
    WidgetSummary(freeBytes: freeBytes, sweepableBytes: sweepableBytes, scanDate: scanDate, limitGB: limitGB)
  }

  /// After a scheduled cleanup: free space is fresh, but what can be swept is no longer measured.
  public static func afterCleanup(freeBytes: Int64, limitGB: Int) -> WidgetSummary {
    WidgetSummary(freeBytes: freeBytes, sweepableBytes: nil, scanDate: nil, limitGB: limitGB)
  }
}

public enum WidgetSummaryFile {
  public static let appGroup = "group.io.github.gutoglup.Vassoura"
  public static let fileName = "widget-summary.json"

  /// The file in the shared App Group, or `nil` when the group isn't available.
  public static func url() -> URL? {
    FileManager.default
      .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
      .appending(path: fileName)
  }

  /// Written in one step, so that the widget never reads half a file.
  public static func write(_ summary: WidgetSummary, to url: URL) throws {
    try JSONEncoder().encode(summary).write(to: url, options: .atomic)
  }

  /// `nil` when there is no file yet, or it can't be read: the widget then says there is no scan.
  public static func read(from url: URL) -> WidgetSummary? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(WidgetSummary.self, from: data)
  }
}
