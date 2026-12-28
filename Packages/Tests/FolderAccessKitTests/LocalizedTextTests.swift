import FolderAccessKit
import Testing

/// The names come from this module's own catalog. A lookup that fails shows the key.
struct LocalizedTextTests {
  @Test func folderTextsAreNotKeys() {
    for kind in AccessFolder.Kind.allCases {
      #expect(!kind.title.hasPrefix("folderAccess."))
      #expect(!kind.reason.hasPrefix("folderAccess."))
    }
  }
}
