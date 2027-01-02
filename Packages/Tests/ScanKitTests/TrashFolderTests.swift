import Foundation
@testable import ScanKit
import Testing

/// Fake paths only: nothing on the disk is read here.
struct TrashFolderTests {
  private let home = URL(filePath: "/Users/fake", directoryHint: .isDirectory)

  private func volume(startup: Bool, mount: URL?) -> VolumeSpace {
    VolumeSpace(
      totalBytes: 500, importantFreeBytes: 100, plainFreeBytes: 100, isStartupDisk: startup,
      mountPoint: mount)
  }

  @Test func startupDiskKeepsItsTrashInTheHomeFolder() {
    let url = TrashFolder.url(on: volume(startup: true, mount: nil), home: home, user: 501)
    #expect(url?.path(percentEncoded: false) == "/Users/fake/.Trash/")
  }

  @Test func externalDiskKeepsATrashPerUserAtItsRoot() {
    let mount = URL(filePath: "/Volumes/Backup", directoryHint: .isDirectory)
    let url = TrashFolder.url(on: volume(startup: false, mount: mount), home: home, user: 501)
    #expect(url?.path(percentEncoded: false) == "/Volumes/Backup/.Trashes/501/")
  }

  @Test func unknownMountPointHasNoTrashToRead() {
    #expect(TrashFolder.url(on: volume(startup: false, mount: nil), home: home, user: 501) == nil)
  }
}
