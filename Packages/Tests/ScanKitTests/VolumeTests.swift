@testable import ScanKit
import Testing

struct VolumeTests {
  @Test func listsOnlyOtherLocalDisksThePersonCanSee() {
    #expect(Volume.isListed(path: "/Volumes/Backup/", isLocal: true, isBrowsable: true))
    #expect(!Volume.isListed(path: "/", isLocal: true, isBrowsable: true))
    #expect(!Volume.isListed(path: "/Volumes/share/", isLocal: false, isBrowsable: true))
    #expect(!Volume.isListed(path: "/System/Volumes/VM", isLocal: true, isBrowsable: false))
  }
}
