import AppKit
import Dependencies
import DependenciesMacros
import RulesKit

/// The harmless things a person can do with a folder. Nothing here removes it.
@DependencyClient
struct FileActionsClient: Sendable {
  var reveal: @Sendable (_ folder: URL) async -> Void
  var copyPath: @Sendable (_ folder: URL) async -> Void
  var openTrash: @Sendable () async -> Void
  var copyText: @Sendable (_ text: String) async -> Void
}

extension FileActionsClient: DependencyKey {
  static let liveValue = Self(
    reveal: { folder in
      await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
    },
    copyPath: { folder in
      await MainActor.run {
        NSPasteboard.general.clearContents()
        _ = NSPasteboard.general.setString(folder.path(percentEncoded: false), forType: .string)
      }
    },
    openTrash: {
      await MainActor.run {
        _ = NSWorkspace.shared.open(HomeFolder.real.appending(path: ".Trash", directoryHint: .isDirectory))
      }
    },
    copyText: { text in
      await MainActor.run {
        NSPasteboard.general.clearContents()
        _ = NSPasteboard.general.setString(text, forType: .string)
      }
    }
  )
  static let testValue = Self()
}

extension DependencyValues {
  var fileActions: FileActionsClient {
    get { self[FileActionsClient.self] }
    set { self[FileActionsClient.self] = newValue }
  }
}
