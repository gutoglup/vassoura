import ComposableArchitecture
import DesignSystem
import RulesKit
import ScanKit
import SwiftUI

/// The last scan as a tree sorted by size.
struct FoldersView: View {
  let store: StoreOf<AppFeature>

  private var folders: StoreOf<FoldersFeature> {
    store.scope(state: \.folders, action: \.folders)
  }

  var body: some View {
    content
      .onChange(of: store.lastScan?.finishedAt, initial: true) {
        folders.send(.scanChanged)
      }
  }

  @ViewBuilder
  private var content: some View {
    if let scan = store.lastScan {
      VStack(spacing: 0) {
        header(scan)
        Divider()
        list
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

  @ViewBuilder
  private var list: some View {
    if folders.rows.isEmpty {
      ContentUnavailableView(
        "Nothing matches",
        systemImage: "line.3.horizontal.decrease.circle",
        description: Text("Turn off a filter to see more folders.")
      )
    } else {
      List(selection: Binding(get: { folders.selection }, set: { folders.send(.rowSelected($0)) })) {
        ForEach(folders.rows) { row in
          TreeRow(store: folders, row: row, isSelected: folders.selection == row.path)
            .tag(row.path)
        }
      }
    }
  }

  private func header(_ scan: IndexedScan) -> some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
      HStack(spacing: Spacing.medium) {
        VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
          Text(summary(scan))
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
      HStack(spacing: Spacing.large) {
        Toggle(
          "Only sweepable",
          isOn: Binding(get: { folders.onlySweepable }, set: { folders.send(.onlySweepableToggled($0)) })
        )
        Toggle(
          "Older than 30 days",
          isOn: Binding(get: { folders.onlyOld }, set: { folders.send(.onlyOldToggled($0)) })
        )
      }
      .toggleStyle(.checkbox)
    }
    .padding(Spacing.large)
  }

  private func summary(_ scan: IndexedScan) -> String {
    let scanned = "\(scan.totalBytes.formatted(.byteCount(style: .file))) scanned"
    guard let free = folders.freeBytes else { return scanned }
    return "\(free.formatted(.byteCount(style: .file))) free · \(scanned)"
  }

  private func details(_ scan: IndexedScan) -> String {
    var parts = ["Scanned \(scan.finishedAt.formatted(.relative(presentation: .named)))"]
    if scan.unreadableCount > 0 { parts.append("\(scan.unreadableCount) folders not readable") }
    if store.scanFailed { parts.append("last refresh failed") }
    return parts.joined(separator: " · ")
  }
}

private struct TreeRow: View {
  let store: StoreOf<FoldersFeature>
  let row: FoldersFeature.Row
  let isSelected: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
        Button {
          store.send(.disclosureTapped(row.path))
        } label: {
          Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
            .frame(width: Spacing.large)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.isExpanded ? "Collapse \(row.name)" : "Expand \(row.name)")
        .opacity(row.isExpandable ? 1 : 0)
        .disabled(!row.isExpandable)

        FolderRow(
          name: row.name,
          owner: row.verdict.owner,
          lastUsed: row.lastUsed,
          sizeInBytes: row.sizeInBytes,
          status: status
        )
      }
      if isSelected { detail }
    }
    .padding(.leading, CGFloat(row.depth) * Spacing.xLarge)
  }

  private var detail: some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      Text(row.verdict.explanation)
        .font(Typography.rowDetail)
      if let command = row.verdict.command {
        Text("Official command: \(command)")
          .font(Typography.rowDetail.monospaced())
          .foregroundStyle(Palette.secondaryText)
          .textSelection(.enabled)
      }
      HStack {
        Button("Reveal in Finder") { store.send(.revealTapped(row.url)) }
        Button("Copy Path") { store.send(.copyPathTapped(row.url)) }
      }
    }
    .padding(.leading, Spacing.xLarge)
    .padding(.bottom, Spacing.small)
  }

  private var status: SweepStatus {
    switch row.verdict.status {
    case .canSweep: .canSweep
    case .review: .review
    case .protected: .protected
    }
  }
}
