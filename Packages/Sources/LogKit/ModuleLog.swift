import Foundation
import os

/// The log of one module, read in Console or with `log show`.
///
/// Nothing that may be personal is logged: no key, folder name or path. So what
/// happened is a fixed text, and of an error only its type and code are kept,
/// because its description and user info often name files.
public struct ModuleLog: Sendable {
  public static let subsystem = "io.github.gutoglup.Vassoura"

  public static let classifier = Self(module: "ClassifierKit")
  public static let alerts = Self(module: "AlertKit")
  public static let app = Self(module: "AppFeature")
  public static let automation = Self(module: "AutomationKit")
  public static let cleanup = Self(module: "CleanKit")
  public static let command = Self(module: "CommandKit")
  public static let folderAccess = Self(module: "FolderAccessKit")
  public static let rules = Self(module: "RulesKit")
  public static let scan = Self(module: "ScanKit")

  private let logger: Logger

  private init(module: String) {
    logger = Logger(subsystem: Self.subsystem, category: module)
  }

  /// A cancelled task is not a failure, so it is left out.
  public func failure(_ what: StaticString, _ error: any Error) {
    guard !(error is CancellationError) else { return }
    let summary = Self.summary(of: error)
    logger.error("\(String(describing: what), privacy: .public): \(summary, privacy: .public)")
  }

  /// For a failure that comes without an error.
  public func failure(_ what: StaticString) {
    logger.error("\(String(describing: what), privacy: .public)")
  }

  public func failure(_ what: StaticString, code: Int32) {
    logger.error("\(String(describing: what), privacy: .public): code \(code, privacy: .public)")
  }

  /// A file that was never written is not a failure.
  public func readFailure(_ what: StaticString, _ error: any Error) {
    guard (error as? CocoaError)?.code != .fileReadNoSuchFile else { return }
    failure(what, error)
  }

  static func summary(of error: any Error) -> String {
    let error = error as NSError
    return "\(error.domain) \(error.code)"
  }
}
