import Foundation
import LogKit
import RulesKit

/// A folder picked by hand, as CleanKit saw it when it asked the person to
/// confirm. Any folder can be picked, so more is refused than for a suggestion,
/// and the Trash is the only place it can go.
public struct FolderReview: Equatable, Sendable {
  public var folder: URL
  /// The folder that was scanned. It is never removed, nor anything that holds it.
  public var scanRoot: URL
  /// What the screen said about the folder.
  public var offeredAs: FolderVerdict.Status
  public var sizeInBytes: Int64
  /// No rule knows the folder.
  public var isUnrecognized: Bool
  /// No rule knows the folder, and it is in a git repository, is one, or holds
  /// one. The person has to be told: work that is nowhere else could be lost.
  public var isInRepository: Bool
  /// What was inside. One made by hand matches no folder, so nothing is moved.
  var snapshot = FolderSnapshot()

  public init(
    folder: URL, scanRoot: URL, offeredAs: FolderVerdict.Status, sizeInBytes: Int64, isUnrecognized: Bool,
    isInRepository: Bool = false
  ) {
    self.folder = folder
    self.scanRoot = scanRoot
    self.offeredAs = offeredAs
    self.sizeInBytes = sizeInBytes
    self.isUnrecognized = isUnrecognized
    self.isInRepository = isInRepository
  }

  public var item: CleanItem {
    CleanItem(folder: folder, method: .trash, offeredAs: offeredAs)
  }
}

/// Enough about everything in a folder to notice that it is not the same anymore.
struct FolderSnapshot: Equatable, Sendable {
  var device: UInt64 = 0
  var fileID: UInt64 = 0
  var entries = 0
  var digest = 0

  static func device(of url: URL) -> UInt64? {
    var info = stat()
    guard lstat(url.path(percentEncoded: false).withoutTrailingSlash, &info) == 0 else { return nil }
    return UInt64(truncatingIfNeeded: info.st_dev)
  }

  /// Adds one file or folder. The order of the calls doesn't matter.
  mutating func add(_ path: String, _ info: stat) {
    var hasher = Hasher()
    hasher.combine(path)
    hasher.combine(info.st_ino)
    hasher.combine(info.st_mode)
    hasher.combine(info.st_size)
    hasher.combine(info.st_mtimespec.tv_sec)
    hasher.combine(info.st_mtimespec.tv_nsec)
    entries += 1
    digest &+= hasher.finalize()
  }
}

/// What a walk through a picked folder found.
private struct Contents {
  var snapshot = FolderSnapshot()
  var sizeInBytes: Int64 = 0
  /// Rules of the folders inside: their owners must be closed too.
  var ruleIDs: Set<String> = []
  var hasRepository = false
}

extension Cleaner {
  /// Packages macOS keeps a photo, music or TV library in, wherever they are.
  private static let mediaLibraries = [
    ".photoslibrary", ".photolibrary", ".migratedphotolibrary", ".musiclibrary", ".tvlibrary",
  ]

  func refusalToTrash(_ folder: URL, scanRoot: URL) -> CleanRefusal? {
    do {
      _ = try allowedByPath(folder, scanRoot: scanRoot)
      return nil
    } catch {
      return error
    }
  }

  func review(
    _ folder: URL, scanRoot: URL, offeredAs: FolderVerdict.Status
  ) async throws(CleanRefusal) -> FolderReview {
    let found = try allowedByPath(folder, scanRoot: scanRoot)
    guard offeredAs != .protected else { throw .protected }
    try await confirm(CleanItem(folder: folder, offeredAs: offeredAs), found)
    let contents = try inspect(folder, found)
    var review = FolderReview(
      folder: folder, scanRoot: scanRoot, offeredAs: offeredAs, sizeInBytes: contents.sizeInBytes,
      // A project's packages that were looked at and offered are known.
      isUnrecognized: found.ruleID == nil && offeredAs != .canSweep,
      isInRepository: holdsRepositoryWork(folder, found, contents)
    )
    review.snapshot = contents.snapshot
    return review
  }

  func trash(_ review: FolderReview) async -> CleanOutcome {
    var outcome = CleanOutcome(item: review.item)
    do {
      try history.prepare()
    } catch {
      ModuleLog.cleanup.failure("The history can't be written, so nothing was moved", error)
      outcome.refusal = .historyUnavailable
      return outcome
    }
    do {
      try await move(review, &outcome)
    } catch {
      outcome.refusal = error
    }
    record(outcome)
    return outcome
  }

  private func move(_ review: FolderReview, _ outcome: inout CleanOutcome) async throws(CleanRefusal) {
    let found = try allowedByPath(review.folder, scanRoot: review.scanRoot)
    guard review.offeredAs != .protected else { throw .protected }
    try await confirm(review.item, found)
    let contents = try inspect(review.folder, found)
    guard contents.snapshot == review.snapshot else { throw .changedSinceReview }
    // It became part of a repository, and the person wasn't told.
    guard review.isInRepository || !holdsRepositoryWork(review.folder, found, contents) else {
      throw .changedSinceReview
    }
    // Looking inside takes time: check the path once more, right before moving.
    _ = try allowedByPath(review.folder, scanRoot: review.scanRoot)
    var info = stat()
    guard lstat(review.folder.path(percentEncoded: false).withoutTrailingSlash, &info) == 0,
      UInt64(info.st_ino) == review.snapshot.fileID
    else { throw .changedSinceReview }
    do {
      let inTrash = try moveToTrash(review.folder)
      if let inTrash {
        outcome.trashed = TrashedItem(
          trashPath: inTrash.path(percentEncoded: false),
          device: UInt64(truncatingIfNeeded: info.st_dev), fileID: review.snapshot.fileID)
      }
    } catch {
      // It stays where it is: there is no other way to remove it.
      ModuleLog.cleanup.failure("A folder couldn't be moved to the Trash", error)
      throw .failed(error.localizedDescription)
    }
    outcome.trashedBytes = contents.sizeInBytes
  }

  /// Everything that can be told without looking inside the folder.
  private func allowedByPath(_ folder: URL, scanRoot: URL) throws(CleanRefusal) -> FolderVerdict {
    guard !isRoot() else { throw .runningAsRoot }
    try checkKept(folder)
    try checkPlace(folder, scanRoot: scanRoot)
    let found = verdict(folder)
    guard found.status != .protected else { throw .protected }
    guard !found.isUserData, !folder.pathComponents.contains(where: Self.isMediaLibrary) else { throw .userData }
    // Without its `.git`, or with a part missing, a repository stops working.
    guard !folder.pathComponents.contains(where: { $0.lowercased() == ".git" }) else { throw .repository }
    if let app = apps.owner(holder(of: folder, found) ?? "") { throw .appRunning(app) }
    return found
  }

  /// Nobody knows this folder, and there is a `.git` above it or somewhere inside.
  private func holdsRepositoryWork(_ folder: URL, _ found: FolderVerdict, _ contents: Contents) -> Bool {
    found.ruleID == nil && !isProjectPackages(folder, found)
      && (contents.hasRepository || protection.isInsideRepository(folder))
  }

  /// Where the folder is, whatever it holds.
  private func checkPlace(_ folder: URL, scanRoot: URL) throws(CleanRefusal) {
    guard !protection.isWholeHome(folder), !Protection.isStrictlyInside(scanRoot, folder),
      folder.standardizedFileURL.pathComponents != scanRoot.standardizedFileURL.pathComponents
    else { throw .wholeFolder }
    try checkProtection(folder)
    guard Protection.isStrictlyInside(folder, scanRoot) else { throw .wholeFolder }
    guard !protection.isInTrash(folder) else { throw .inTrash }
    guard let disk = device(folder), disk == device(protection.homeFolder) else { throw .otherVolume }
    if let granted = granted() {
      // Inside one, not one itself: moving it would take the access with it.
      guard granted.contains(where: { Protection.isStrictlyInside(folder, $0) }) else { throw .notGranted }
    }
  }

  /// What CleanKit protects anywhere, saying when it is something inside.
  private func checkProtection(_ folder: URL) throws(CleanRefusal) {
    do {
      try protection.check(folder)
    } catch {
      if error == .protected || error == .userData, protection.holdsProtected(folder) { throw .containsProtected }
      throw error
    }
  }

  /// Walks all of the folder. Links are not followed: they are moved as links.
  private func inspect(_ folder: URL, _ found: FolderVerdict) throws(CleanRefusal) -> Contents {
    var contents = Contents()
    var info = stat()
    let root = folder.path(percentEncoded: false).withoutTrailingSlash
    guard lstat(root, &info) == 0 else { throw .missing }
    guard info.st_mode & S_IFMT == S_IFDIR else { throw .changedSinceReview }
    guard let disk = device(folder) else { throw .otherVolume }
    contents.snapshot.device = disk
    contents.snapshot.fileID = UInt64(info.st_ino)
    contents.snapshot.add(root, info)

    var isUnreadable = false
    var freed = FreedBytes()
    let files = FileManager.default.enumerator(
      at: folder, includingPropertiesForKeys: nil,
      errorHandler: { _, _ in
        isUnreadable = true
        return true
      }
    )
    while let url = files?.nextObject() as? URL {
      let path = url.path(percentEncoded: false).withoutTrailingSlash
      guard lstat(path, &info) == 0 else { throw .changedSinceReview }
      contents.snapshot.add(path, info)
      if url.lastPathComponent.lowercased() == ".git" { contents.hasRepository = true }
      if info.st_mode & S_IFMT == S_IFDIR {
        if let ruleID = try ruleOfInnerFolder(url, disk: disk) { contents.ruleIDs.insert(ruleID) }
      } else if info.st_mode & S_IFMT == S_IFREG {
        freed.add(info, bytes: Int64(info.st_blocks) * 512)
      }
    }
    // What can't be read could be anything.
    guard files != nil, !isUnreadable else { throw .unreadable }
    contents.sizeInBytes = freed.total
    try check(contents)
    return contents
  }

  /// What depends on everything that was found inside.
  private func check(_ contents: Contents) throws(CleanRefusal) {
    for ruleID in contents.ruleIDs.sorted() {
      if let app = apps.owner(ruleID) { throw .appRunning(app) }
    }
  }

  /// Refuses a folder inside that has to be kept, and tells which rule knows it.
  private func ruleOfInnerFolder(_ folder: URL, disk: UInt64) throws(CleanRefusal) -> String? {
    guard device(folder) == disk else { throw .otherVolume }
    guard !Self.isMediaLibrary(folder.lastPathComponent) else { throw .containsProtected }
    let inner = verdict(folder)
    guard inner.status != .protected, !inner.isUserData else { throw .containsProtected }
    return holder(of: folder, inner)
  }

  /// The rule that tells whose work holds a folder back. No rule knows a build
  /// folder, so its contents say what wrote it.
  private func holder(of folder: URL, _ verdict: FolderVerdict) -> String? {
    verdict.ruleID ?? builds.recognize(folder)?.ruleID
  }

  private static func isMediaLibrary(_ name: String) -> Bool {
    mediaLibraries.contains { name.lowercased().hasSuffix($0) }
  }
}
