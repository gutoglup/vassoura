import Foundation
import RulesKit

/// How a reviewed item is removed.
public enum CleanMethod: String, Codable, Equatable, Sendable {
  /// The default: it can be put back.
  case trash
  /// The tool that owns the folder cleans it.
  case officialCommand
  /// Skips the Trash. Only ever chosen by the person, item by item.
  case deletePermanently
}

/// One folder the person reviewed and chose to clean.
public struct CleanItem: Equatable, Sendable {
  public var folder: URL
  public var method: CleanMethod
  /// What the screen said about the folder when the person chose it. If the
  /// folder no longer deserves it, nothing is removed.
  public var offeredAs: FolderVerdict.Status

  public init(folder: URL, method: CleanMethod = .trash, offeredAs: FolderVerdict.Status) {
    self.folder = folder
    self.method = method
    self.offeredAs = offeredAs
  }
}

/// Why an item was left alone.
public enum CleanRefusal: Error, Equatable, Sendable {
  case runningAsRoot
  case missing
  case symbolicLink
  case outsideHome
  case protected
  case userData
  case repository
  case changedSinceReview
  case appRunning(String)
  case noOfficialCommand
  case commandNotFound(String)
  case commandFailed(String)
  case historyUnavailable
  case failed(String)

  public var message: String {
    switch self {
    case .runningAsRoot: String(localized: "Vassoura never cleans as root. Nothing was removed.")
    case .missing: String(localized: "The folder is no longer there.")
    case .symbolicLink: String(localized: "This is a link to another place. Nothing was removed.")
    case .outsideHome: String(localized: "Only folders inside your home folder can be removed.")
    case .protected: String(localized: "This folder is protected. Nothing was removed.")
    case .userData: String(localized: "This folder holds your data, so it is never removed as files.")
    case .repository: String(localized: "This is part of a git repository. Nothing was removed.")
    case .changedSinceReview: String(localized: "The folder changed since you reviewed it. Scan again.")
    case .appRunning(let app): String(localized: "\(app) is open. Quit it, then try again.")
    case .noOfficialCommand: String(localized: "There is no official command for this folder.")
    case .commandNotFound(let name): String(localized: "The \(name) command wasn't found. Nothing was removed.")
    case .commandFailed(let name): String(localized: "The \(name) command failed.")
    case .historyUnavailable: String(localized: "The history can't be written, so nothing was removed.")
    case .failed(let reason): String(localized: "It could not be removed: \(reason)")
    }
  }
}

public struct CleanOutcome: Equatable, Sendable {
  public var item: CleanItem
  /// Gone from the disk now.
  public var freedBytes: Int64
  /// In the Trash: freed once it is emptied.
  public var trashedBytes: Int64
  /// `nil` when the item was cleaned.
  public var refusal: CleanRefusal?

  public init(item: CleanItem, freedBytes: Int64 = 0, trashedBytes: Int64 = 0, refusal: CleanRefusal? = nil) {
    self.item = item
    self.freedBytes = freedBytes
    self.trashedBytes = trashedBytes
    self.refusal = refusal
  }
}
