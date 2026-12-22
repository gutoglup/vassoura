import ComposableArchitecture
import DesignSystem
import ScanKit
import SwiftUI

/// The last scan's top-level folders. The full tree is a later screen.
struct FoldersView: View {
  let store: StoreOf<AppFeature>

  var body: some View {
    if let scan = store.lastScan {
      VStack(spacing: 0) {
        header(scan)
        Divider()
        List(scan.folders) { folder in
          HStack {
            Text(folder.name)
              .font(Typography.rowTitle)
              .lineLimit(1)
              .truncationMode(.middle)
            Spacer(minLength: Spacing.large)
            Text(folder.totalBytes, format: .byteCount(style: .file))
              .font(Typography.size)
          }
          .padding(.vertical, Spacing.xSmall)
          .accessibilityElement(children: .combine)
        }
      }
    } else if store.isScanning {
      ProgressView("Scanning… \(store.progress?.foldersScanned ?? 0) folders")
    } else {
      ContentUnavailableView {
        Label("No scan yet", systemImage: "folder")
      } description: {
        Text(store.scanFailed ? "The scan could not finish." : "See what takes up space in your home folder.")
      } actions: {
        Button("Scan Home Folder") { store.send(.scanButtonTapped) }
      }
    }
  }

  private func header(_ scan: IndexedScan) -> some View {
    HStack(spacing: Spacing.medium) {
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text(scan.totalBytes, format: .byteCount(style: .file))
          .font(Typography.headline)
        Text(details(scan))
          .font(Typography.rowDetail)
          .foregroundStyle(Palette.secondaryText)
      }
      Spacer()
      if store.isScanning {
        ProgressView()
          .controlSize(.small)
        Text("Refreshing…")
          .foregroundStyle(Palette.secondaryText)
      } else {
        Button("Scan Again") { store.send(.scanButtonTapped) }
      }
    }
    .padding(Spacing.large)
  }

  private func details(_ scan: IndexedScan) -> String {
    var parts = ["Scanned \(scan.finishedAt.formatted(.relative(presentation: .named)))"]
    if scan.unreadableCount > 0 { parts.append("\(scan.unreadableCount) folders not readable") }
    if store.scanFailed { parts.append("last refresh failed") }
    return parts.joined(separator: " · ")
  }
}
