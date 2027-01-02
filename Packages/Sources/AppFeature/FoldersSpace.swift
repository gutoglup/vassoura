import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit

extension FoldersFeature {
  /// Reads the disk, the Trash and the snapshots behind the explanation of the used space.
  /// Read when opened, not on every scan: the Trash and snapshots may change.
  func readSpace(_ root: URL?) -> Effect<Action> {
    guard let root else { return .none }
    let volume = volume, space = space
    return .run { send in
      let disk = volume.space(root)
      let trash = disk.flatMap {
        TrashFolder.url(on: $0, home: HomeFolder.real, user: getuid())
      }
      await send(
        .spaceLoaded(
          SpaceReading(
            volume: disk,
            trashBytes: trash.flatMap { space.trashBytes($0) },
            snapshotDates: disk?.isStartupDisk == true ? space.snapshotDates() : nil,
            trashFolder: trash)))
    }
  }
}

extension FoldersFeature.State {
  /// The explanation of the used space. `nil` until the disk and the scan are read.
  public var spaceAccount: SpaceAccount? {
    guard let scan, let volume = spaceReading?.volume else { return nil }
    return SpaceAccount.make(
      volume: volume, foldersBytes: scan.totalBytes, trashBytes: spaceReading?.trashBytes,
      snapshotDates: spaceReading?.snapshotDates, unreadableFolders: scan.unreadableCount)
  }
}
