import Foundation

/// What to scan and how.
public struct ScanRequest: Equatable, Sendable {
  public var root: URL
  /// Upper bound on folders being read at the same time.
  public var maxConcurrentReads: Int
  /// Whether to descend into folders that live on another volume than `root`.
  /// Off by default, which also keeps the APFS Data volume from being counted
  /// twice when it is reachable through firmlinks.
  public var crossesVolumes: Bool
  /// When set, only these folders inside `root` are read, and the folders
  /// leading to them hold nothing else. For an app that may not list `root`.
  public var onlyFolders: [URL]?
  /// Leaves the Photos, Music and TV libraries unread, and reports them as not
  /// readable. macOS asks the person for access when an app without Full Disk
  /// Access reads one.
  public var skipsMediaLibraries: Bool
  /// Where `root` is below the folder an update started from.
  var rootPath: [String] = []
  /// Files at least this big (allocated bytes) are kept in the result. Tests lower it.
  var largeFileThreshold: Int64 = LargeFile.threshold

  public init(
    root: URL,
    maxConcurrentReads: Int = Self.defaultConcurrency,
    crossesVolumes: Bool = false,
    onlyFolders: [URL]? = nil,
    skipsMediaLibraries: Bool = false
  ) {
    self.root = root
    self.maxConcurrentReads = max(1, maxConcurrentReads)
    self.crossesVolumes = crossesVolumes
    self.onlyFolders = onlyFolders
    self.skipsMediaLibraries = skipsMediaLibraries
  }

  /// Where macOS keeps the photo library of the person whose home this is.
  public static func picturesFolder(in home: URL) -> URL {
    home.appending(path: "Pictures", directoryHint: .isDirectory)
  }

  public static var defaultConcurrency: Int {
    min(8, max(2, ProcessInfo.processInfo.activeProcessorCount))
  }
}

/// Whether the folder at this path, from the home folder, is one macOS guards
/// as a photo or media library.
public func isMediaLibrary(_ path: [String]) -> Bool {
  guard let name = path.last?.lowercased() else { return false }
  let packages = [".photoslibrary", ".photolibrary", ".migratedphotolibrary", ".musiclibrary", ".tvlibrary"]
  return packages.contains { name.hasSuffix($0) }
    || [["Music", "Music"], ["Music", "iTunes"], ["Movies", "TV"]].contains(path)
}

/// A folder with the files directly inside it.
///
/// Sizes are *allocated* bytes on disk, not logical sizes.
public struct FolderNode: Equatable, Identifiable, Sendable {
  public typealias ID = Int // swiftlint:disable:this type_name
  public let id: ID
  public let parentID: ID?
  /// Only the name: a `URL` per folder is most of the memory of a large scan.
  /// `ScanResult.url(of:)` gives the whole one.
  public let name: String
  /// Allocated bytes of the files directly in this folder (hard links counted once).
  public internal(set) var ownBytes: Int64 = 0
  /// Allocated bytes of this folder and everything below it.
  public internal(set) var totalBytes: Int64 = 0
  /// Part of `totalBytes` that is only approximate because the files may share blocks (APFS clones).
  public internal(set) var approximateBytes: Int64 = 0
  /// Purgeable bytes below this folder. They are *not* part of `totalBytes`.
  public internal(set) var purgeableBytes: Int64 = 0
  public internal(set) var fileCount = 0
  /// Newest modification date of anything below this folder.
  public internal(set) var lastModified: Date?
  /// Newest access date of any file below this folder.
  public internal(set) var lastAccessed: Date?
  public internal(set) var childIDs: [ID] = []
  /// Inode of the folder, to notice another folder that took its name.
  var fileID: UInt64 = 0
  /// What the folder says by itself, before adding what is below it.
  var own = OwnValues()
}

extension [FolderNode] {
  /// The URL of the folder `id`, when the first folder is at `root`.
  func url(of id: FolderNode.ID, root: URL) -> URL {
    var names: [String] = []
    var node = self[id]
    while let parent = node.parentID {
      names.append(node.name)
      node = self[parent]
    }
    guard !names.isEmpty else { return root }
    return root.appending(path: names.reversed().joined(separator: "/"), directoryHint: .isDirectory)
  }
}

/// A file big enough to explain the space of its folder. Only files outside
/// packages are kept, and only regular files that are not purgeable.
public struct LargeFile: Equatable, Sendable {
  /// 500 MB, in allocated bytes. Smaller files are not listed.
  public static let threshold: Int64 = 500_000_000

  public let folderID: FolderNode.ID
  public let name: String
  public let allocatedBytes: Int64
  public let lastModified: Date?
  public let lastAccessed: Date?

  public init(
    folderID: FolderNode.ID, name: String, allocatedBytes: Int64, lastModified: Date?, lastAccessed: Date?
  ) {
    self.folderID = folderID
    self.name = name
    self.allocatedBytes = allocatedBytes
    self.lastModified = lastModified
    self.lastAccessed = lastAccessed
  }
}

/// Folders that macOS shows as one item: their inside is not listed as files.
func isPackageName(_ name: String) -> Bool {
  packageExtensions.contains((name as NSString).pathExtension.lowercased())
}

private let packageExtensions: Set<String> = [
  "app", "bundle", "framework", "pkg", "xcarchive", "photoslibrary", "musiclibrary", "tvlibrary",
  "imovielibrary", "fcpbundle", "logicx", "band", "vmwarevm", "pvm", "utm",
]

struct OwnValues: Equatable, Sendable {
  var approximateBytes: Int64 = 0
  var purgeableBytes: Int64 = 0
  var lastModified: Date?
  var lastAccessed: Date?
}

/// A file with several names, and the folder its bytes were counted in.
struct LinkClaim: Equatable, Sendable {
  let file: FileKey
  let folderID: FolderNode.ID
}

struct FileKey: Hashable, Sendable {
  let device: UInt32
  let fileID: UInt64
}

/// A folder the scanner could not read. Reported, never skipped silently.
public struct UnreadableFolder: Equatable, Sendable {
  public enum Reason: Equatable, Sendable {
    /// Permission denied: typically Full Disk Access is missing.
    case permissionDenied
    case other(errno: Int32)
  }

  public let url: URL
  public let reason: Reason
  /// Which of the scan's folders this is.
  let folderID: FolderNode.ID
}

public struct ScanProgress: Equatable, Sendable {
  public var foldersScanned = 0
  public var filesScanned = 0
  public var bytesFound: Int64 = 0
  public var currentFolder: URL?
}

public struct ScanResult: Equatable, Sendable {
  public let root: URL
  /// Folders in discovery order; the first one is the root.
  public let folders: [FolderNode]
  public let unreadable: [UnreadableFolder]
  public let totalBytes: Int64
  public let approximateBytes: Int64
  public let purgeableBytes: Int64
  public let fileCount: Int
  public let duration: Duration
  var links: [LinkClaim] = []
  /// Large files, in discovery order. Sorted by the caller when shown.
  var largeFiles: [LargeFile] = []

  public var rootNode: FolderNode? { folders.first }
  /// Where a folder of this scan is. Built on each call.
  public func url(of id: FolderNode.ID) -> URL { folders.url(of: id, root: root) }
  /// Whether the scan is complete, or some folders were unreadable (limited mode).
  public var isComplete: Bool { unreadable.isEmpty }
}

public enum ScanEvent: Equatable, Sendable {
  case progress(ScanProgress)
  case finished(ScanResult)
}

public enum ScanError: Error, Equatable, Sendable {
  case rootNotReadable(UnreadableFolder)
}
