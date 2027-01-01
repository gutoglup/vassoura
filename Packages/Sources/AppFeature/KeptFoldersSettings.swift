import CleanKit
import Dependencies
import Foundation
import SwiftUI

/// The folders the person kept for good, with a way to suggest each one again.
struct KeptFoldersSection: View {
  @Dependency(\.keptFolders) private var keptFolders
  @State private var kept: [URL] = []
  @State private var isReadable = true

  var body: some View {
    Section(.settingsKeptTitle) {
      Text(.settingsKeptDetail)
        .detailStyle()
      if !isReadable {
        Text(.settingsKeptUnreadable)
          .foregroundStyle(.red)
      } else if kept.isEmpty {
        Text(.settingsKeptEmpty)
          .foregroundStyle(.secondary)
      }
      ForEach(kept, id: \.self) { folder in
        HStack {
          Text(KeptFoldersSection.displayPath(folder))
            .lineLimit(1)
            .truncationMode(.middle)
          if KeptFoldersSection.isMissing(folder) {
            Text(.settingsKeptNotFound)
              .foregroundStyle(.red)
          }
          Spacer()
          Button(.settingsKeptSuggestAgainButton) { suggestAgain(folder) }
            .buttonStyle(.link)
        }
      }
    }
    .onAppear(perform: reload)
  }

  private func reload() {
    do {
      kept = try keptFolders.load()
      isReadable = true
    } catch {
      kept = []
      isReadable = false
    }
  }

  private func suggestAgain(_ folder: URL) {
    do {
      try keptFolders.stopKeeping(folder)
    } catch {
      isReadable = false
      return
    }
    reload()
  }

  /// A kept folder that is gone: nothing is there to keep, and it can be taken off the list.
  static func isMissing(_ folder: URL) -> Bool {
    !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false))
  }

  /// The folder's path without the trailing slash that `URL` adds to directories.
  static func displayPath(_ folder: URL) -> String {
    var path = folder.path(percentEncoded: false)
    while path.count > 1, path.hasSuffix("/") {
      path.removeLast()
    }
    return path
  }
}
