import Foundation
import LogKit
import RulesKit

/// Removes reviewed items, one at a time. Every check is made again here,
/// right before acting: what a screen showed may be minutes old.
struct Cleaner: Sendable {
  var protection: Protection
  var history: CleanHistory
  var apps: RunningApps
  var commands: CommandRunner
  /// Whether the person asked to end the command in progress.
  var isStopRequested: @Sendable () -> Bool = { false }
  var verdict: @Sendable (URL) -> FolderVerdict
  var project: @Sendable (_ nodeModules: URL) async -> NodeProject?
  var builds: BuildFolderClient = .previewValue
  /// Returns where the Trash put the item, when the system tells.
  var moveToTrash: @Sendable (URL) throws -> URL?
  var delete: @Sendable (URL) throws -> Void
  var now: @Sendable () -> Date
  var isRoot: @Sendable () -> Bool
  /// The folders the sandboxed edition was given. `nil` outside the sandbox.
  var granted: @Sendable () -> [URL]? = { nil }
  /// The disk a folder is on, or `nil` when it can't be told.
  var device: @Sendable (URL) -> UInt64? = { FolderSnapshot.device(of: $0) }
  /// The folders the person keeps. Throws when the list can't be read.
  var kept: @Sendable () throws -> [URL] = { [] }
  /// Runs once the folder is measured, before the last checks. Tests use it to
  /// change the folder while it is being measured.
  var afterMeasuring: @Sendable (URL) -> Void = { _ in }

  func clean(_ item: CleanItem) async -> CleanOutcome {
    var outcome = CleanOutcome(item: item)
    do {
      try history.prepare()
    } catch {
      ModuleLog.cleanup.failure("The history can't be written, so nothing was cleaned", error)
      outcome.refusal = .historyUnavailable
      return outcome
    }
    do {
      try await perform(item, &outcome)
    } catch {
      outcome.refusal = error
    }
    record(outcome)
    return outcome
  }

  private func perform(_ item: CleanItem, _ outcome: inout CleanOutcome) async throws(CleanRefusal) {
    guard !isRoot() else { throw .runningAsRoot }
    try checkKept(item.folder)
    let found = verdict(item.folder)
    guard found.status != .protected, item.offeredAs != .protected else { throw .protected }
    try await confirm(item, found)

    switch item.method {
    case .officialCommand:
      try run(item, found, &outcome)
    case .trash, .deletePermanently:
      try await remove(item, found, &outcome)
    }
  }

  /// A kept folder is never cleaned, whoever asks. The list is read again here,
  /// and when it can't be read nothing is cleaned.
  func checkKept(_ folder: URL) throws(CleanRefusal) {
    let kept: [URL]
    do {
      kept = try self.kept()
    } catch {
      ModuleLog.cleanup.failure("The kept folders can't be read, so nothing was cleaned", error)
      throw .keptUnreadable
    }
    if let other = KeptFolders.overlaps(folder, kept) { throw .kept(folder: other.lastPathComponent) }
  }

  /// The folder must still deserve what it was offered as.
  func confirm(_ item: CleanItem, _ found: FolderVerdict) async throws(CleanRefusal) {
    guard item.offeredAs == .canSweep, found.status != .canSweep else { return }
    // Project packages and build folders are offered by looking at the project,
    // so look again.
    let looked =
      if isProjectPackages(item.folder, found) {
        await project(item.folder)?.verdict(now: now())
      } else {
        await buildProject(item.folder, found)?.verdict(now: now())
      }
    guard looked?.status == .canSweep else { throw .changedSinceReview }
  }

  /// A build folder of the project it is in, when no rule speaks for it.
  private func buildProject(_ folder: URL, _ verdict: FolderVerdict) async -> BuildProject? {
    verdict.ruleID == nil ? await builds.inspect(folder) : nil
  }

  private func run(
    _ item: CleanItem, _ found: FolderVerdict, _ outcome: inout CleanOutcome
  ) throws(CleanRefusal) {
    guard let ruleID = found.ruleID, let command = OfficialCommand.byRule[ruleID] else {
      throw .noOfficialCommand
    }
    if let app = apps.owner(ruleID) { throw .appRunning(app) }
    guard let before = Self.size(of: item.folder, stopped: isStopRequested) else {
      throw .stoppedWhileMeasuring
    }
    do {
      try commands.run(command, isStopRequested)
    } catch {
      // The command may have freed space before it failed, timed out or stopped.
      outcome.freedBytes = max(0, before - (Self.size(of: item.folder) ?? before))
      throw error
    }
    outcome.freedBytes = max(0, before - (Self.size(of: item.folder) ?? before))
  }

  private func remove(
    _ item: CleanItem, _ found: FolderVerdict, _ outcome: inout CleanOutcome
  ) async throws(CleanRefusal) {
    guard !found.isUserData else { throw .userData }
    try protection.check(item.folder)
    let build = await buildProject(item.folder, found)
    // Nobody knows this folder, so work in a repository could be lost.
    if found.ruleID == nil, !isProjectPackages(item.folder, found), build == nil,
      protection.isInsideRepository(item.folder) || Self.containsRepository(item.folder) {
      throw .repository
    }
    // What holds a build folder back is told by its contents, even when the
    // project around it can't be read.
    let ruleID = found.ruleID ?? builds.recognize(item.folder)?.ruleID ?? ""
    if let app = apps.owner(ruleID) { throw .appRunning(app) }

    let path = item.folder.path(percentEncoded: false)
    guard let before = FolderState(path: path) else { throw .missing }
    let size = try measureUnchanged(item, ruleID, path, before)
    // Once more, in case the folder was swapped for a link meanwhile.
    try protection.check(item.folder)
    do {
      if item.method == .trash {
        let inTrash = try moveToTrash(item.folder)
        outcome.trashedBytes = size
        if let inTrash {
          outcome.trashed = TrashedItem(
            trashPath: inTrash.path(percentEncoded: false),
            device: before.identity.device, fileID: before.identity.fileID)
        }
      } else {
        try delete(item.folder)
        outcome.freedBytes = size
      }
    } catch {
      ModuleLog.cleanup.failure("An item couldn't be removed", error)
      // A removal that stopped halfway has already freed what it removed.
      if item.method == .deletePermanently {
        outcome.freedBytes = max(0, size - (Self.size(of: item.folder) ?? size))
      }
      throw .failed(error.localizedDescription)
    }
  }

  /// Measures the folder, then checks that it is still the one read before.
  /// Stop while measuring leaves the folder where it is.
  private func measureUnchanged(
    _ item: CleanItem, _ ruleID: String, _ path: String, _ before: FolderState
  ) throws(CleanRefusal) -> Int64 {
    guard let size = Self.size(of: item.folder, stopped: isStopRequested) else {
      throw .stoppedWhileMeasuring
    }
    afterMeasuring(item.folder)
    // Measuring takes time, so the last checks come after it, right before
    // removing. When in doubt, the folder stays.
    if let app = apps.owner(ruleID) { throw .appRunning(app) }
    guard FolderState(path: path) == before else { throw .changedWhileMeasured }
    return size
  }

  func record(_ outcome: CleanOutcome) {
    let result: CleanRecord.Result =
      switch (outcome.refusal, outcome.item.method) {
      case (.some, _): .notCleaned
      case (nil, .trash): .movedToTrash
      case (nil, .officialCommand): .officialCommand
      case (nil, .deletePermanently): .deletedPermanently
      }
    let line = CleanRecord(
      date: now(), path: outcome.item.folder.path(percentEncoded: false), result: result,
      freedBytes: outcome.freedBytes, trashedBytes: outcome.trashedBytes, note: outcome.refusal?.message,
      trashed: outcome.trashed
    )
    do {
      try history.append(line)
    } catch {
      ModuleLog.cleanup.failure("A cleanup couldn't be added to the history", error)
    }
  }

  func isProjectPackages(_ folder: URL, _ verdict: FolderVerdict) -> Bool {
    folder.lastPathComponent == "node_modules" && verdict.ruleID == nil
  }

  /// A `.git` at any depth. A folder that can't be read counts as having one.
  private static func containsRepository(_ folder: URL) -> Bool {
    var unreadable = false
    let files = FileManager.default.enumerator(
      at: folder, includingPropertiesForKeys: nil,
      errorHandler: { _, _ in
        unreadable = true
        return true
      }
    )
    while let url = files?.nextObject() as? URL {
      if url.lastPathComponent == ".git" { return true }
    }
    return unreadable
  }

  /// What removing the folder frees: the allocated bytes of the files below it
  /// that keep no name outside. Symbolic links are not followed.
  /// The allocated size of the files in a folder, or `nil` when `stopped` answers yes first.
  private static func size(of folder: URL, stopped: @Sendable () -> Bool = { false }) -> Int64? {
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
    var freed = FreedBytes()
    while let url = files?.nextObject() as? URL {
      if stopped() { return nil }
      let values = try? url.resourceValues(forKeys: keys)
      var info = stat()
      guard values?.isRegularFile == true, lstat(url.path(percentEncoded: false), &info) == 0 else { continue }
      freed.add(info, bytes: Int64(values?.totalFileAllocatedSize ?? 0))
    }
    return freed.total
  }
}

/// What a folder is, as `lstat` tells it: its identity, and when its entries
/// last changed. A folder replaced at the same path, or by a link, differs.
struct FolderState: Equatable {
  let identity: FileIdentity
  let modified: Int64

  init?(path: String) {
    var info = stat()
    guard let identity = FileIdentity(path: path), lstat(path, &info) == 0 else { return nil }
    self.identity = identity
    modified = Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
  }
}
