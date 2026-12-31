import CleanKit
import Dependencies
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
          Text(folder.path(percentEncoded: false))
            .lineLimit(1)
            .truncationMode(.middle)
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
}
