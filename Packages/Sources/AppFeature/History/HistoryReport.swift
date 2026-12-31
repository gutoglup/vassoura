import Foundation
import ScanKit

/// The comparison a report includes.
public struct ReportComparison: Equatable, Sendable {
  public var root: URL
  public var comparison: ScanComparison
}

/// The Markdown report. It never holds a key, and paths under the home folder
/// start with `~`.
struct HistoryReport {
  struct Options: Equatable, Sendable {
    var cleanups = true
    var scans = true
    var comparison = true

    var isEmpty: Bool { !cleanups && !scans && !comparison }
  }

  var date: Date
  var home: URL
  var items: [CleanedItem]
  var scans: [ScanSnapshot]
  var compared: ReportComparison?

  func markdown(_ options: Options) -> String {
    let day = date.formatted(.dateTime.month(.wide).day().year())
    var lines = ["# " + String(localized: .historyReportTitle(date: day))]
    if options.cleanups {
      section(String(localized: .historyReportCleanupsTitle), items.sorted { $0.date > $1.date }.map(line), in: &lines)
    }
    if options.scans {
      section(String(localized: .historyReportScansTitle), scans.map(line), in: &lines)
    }
    if options.comparison, let compared {
      let grew = compared.comparison.grew.map { line($0, compared.root) }
      let shrank = compared.comparison.shrank.map { line($0, compared.root) }
      section(String(localized: .historyReportGrewTitle), grew, in: &lines)
      section(String(localized: .historyReportShrankTitle), shrank, in: &lines)
    }
    return lines.joined(separator: "\n") + "\n"
  }

  /// Fenced, so that columns line up and a folder name is never read as markup.
  private func section(_ title: String, _ rows: [String], in lines: inout [String]) {
    lines += ["", "## \(title)", ""]
    guard !rows.isEmpty else {
      lines.append(String(localized: .historyReportEmpty))
      return
    }
    lines.append("```text")
    lines += rows.map { $0.components(separatedBy: .newlines).joined(separator: " ") }
    lines.append("```")
  }

  private func line(_ item: CleanedItem) -> String {
    let what =
      switch item.result {
      case .movedToTrash: String(localized: .historyReportResultTrashed)
      case .officialCommand: String(localized: .historyReportResultCommand)
      case .deletedPermanently: String(localized: .historyReportResultDeleted)
      case .notCleaned: String(localized: .historyReportResultNotCleaned)
      case .putBack: String(localized: .historyReportResultPutBack)
      }
    let detail = item.result == .notCleaned ? "\(item.name): \(item.detail)" : item.detail
    // A folder left alone was not measured.
    let measured = item.result == .notCleaned ? "-" : size(item.bytes)
    let kind = what.padding(toLength: 16, withPad: " ", startingAt: 0)
    return "\(column(measured))  \(when(item.date))  \(kind)\(detail)"
  }

  private func line(_ scan: ScanSnapshot) -> String {
    let root = HomePath.short(scan.root.path(percentEncoded: false), home: home)
    return "\(column(size(scan.totalBytes)))  \(when(scan.finishedAt))  \(root)"
  }

  private func line(_ change: FolderChange, _ root: URL) -> String {
    let folder = change.path.reduce(root) { $0.appending(path: $1) }
    let sign = change.delta > 0 ? "+" : "−"
    let path = HomePath.short(folder.path(percentEncoded: false), home: home)
    return "\(column(sign + size(abs(change.delta))))  \(path)"
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  /// Right aligned, so that sizes line up.
  private func column(_ text: String) -> String {
    String(repeating: " ", count: max(0, 10 - text.count)) + text
  }

  private func when(_ date: Date) -> String {
    date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
  }
}
