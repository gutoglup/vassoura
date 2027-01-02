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
  /// The folder was replaced, or its contents changed, while it was measured.
  case changedWhileMeasured
  /// The home folder, the scanned folder, or one that contains them.
  case wholeFolder
  case containsProtected
  case inTrash
  case otherVolume
  case notGranted
  case unreadable
  case appRunning(String)
  case noOfficialCommand
  case commandNotFound(String)
  /// With the last lines the command wrote about it, when it wrote any.
  case commandFailed(String, output: String = "")
  case commandTimedOut(String, output: String = "")
  /// The person pressed Stop while it ran.
  case commandStopped(String)
  /// The person pressed Stop while the folder was being measured; nothing was removed.
  case stoppedWhileMeasuring
  case historyUnavailable
  case failed(String)
  /// The person keeps this folder, or one inside it or around it.
  case kept(folder: String)
  /// The list of kept folders can't be read: nothing is cleaned without the person.
  case keptUnreadable

  public var message: String {
    switch self {
    case .runningAsRoot: String(localized: .cleanRefusalRunningAsRoot)
    case .missing: String(localized: .cleanRefusalMissing)
    case .symbolicLink: String(localized: .cleanRefusalSymbolicLink)
    case .outsideHome: String(localized: .cleanRefusalOutsideHome)
    case .protected: String(localized: .cleanRefusalProtected)
    case .userData: String(localized: .cleanRefusalUserData)
    case .repository: String(localized: .cleanRefusalRepository)
    case .changedSinceReview: String(localized: .cleanRefusalChangedSinceReview)
    case .changedWhileMeasured: String(localized: .cleanRefusalChangedWhileMeasured)
    case .wholeFolder: String(localized: .cleanRefusalWholeFolder)
    case .containsProtected: String(localized: .cleanRefusalContainsProtected)
    case .inTrash: String(localized: .cleanRefusalInTrash)
    case .otherVolume: String(localized: .cleanRefusalOtherVolume)
    case .notGranted: String(localized: .cleanRefusalNotGranted)
    case .unreadable: String(localized: .cleanRefusalUnreadable)
    case .appRunning(let app): String(localized: .cleanRefusalAppRunning(app: app))
    case .noOfficialCommand: String(localized: .cleanRefusalNoOfficialCommand)
    case .commandNotFound(let name): String(localized: .cleanRefusalCommandNotFound(command: name))
    case let .commandFailed(name, output):
      Self.quoting(output, after: String(localized: .cleanRefusalCommandFailed(command: name)))
    case let .commandTimedOut(name, output):
      Self.quoting(output, after: String(localized: .cleanRefusalCommandTimedOut(command: name)))
    case .commandStopped(let name): String(localized: .cleanRefusalCommandStopped(command: name))
    case .stoppedWhileMeasuring: String(localized: .cleanRefusalStoppedWhileMeasuring)
    case .historyUnavailable: String(localized: .cleanRefusalHistoryUnavailable)
    case .failed(let reason): String(localized: .cleanRefusalFailed(reason: reason))
    case .kept(let folder): String(localized: .cleanRefusalKept(folder: folder))
    case .keptUnreadable: String(localized: .cleanRefusalKeptUnreadable)
    }
  }

  private static func quoting(_ output: String, after message: String) -> String {
    output.isEmpty ? message : "\(message)\n\(output)"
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
  /// Where the Trash put the item, when it was moved there.
  public var trashed: TrashedItem?

  public init(item: CleanItem, freedBytes: Int64 = 0, trashedBytes: Int64 = 0, refusal: CleanRefusal? = nil) {
    self.item = item
    self.freedBytes = freedBytes
    self.trashedBytes = trashedBytes
    self.refusal = refusal
  }
}
