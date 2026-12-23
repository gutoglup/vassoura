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
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        if scan.unreadableCount > 0 { footer(scan.unreadableCount) }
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
    if folders.rows.isEmpty, folders.isSearching {
      ProgressView("Looking for what can be swept…")
    } else if folders.rows.isEmpty, folders.isFiltering {
      ContentUnavailableView {
        Label("Nothing matches", systemImage: "line.3.horizontal.decrease.circle")
      } description: {
        Text(noMatch)
      } actions: {
        Button("Turn Off Filters") { folders.send(.filtersTurnedOff) }
      }
    } else {
      List(selection: Binding(get: { folders.selection }, set: { folders.send(.rowSelected($0)) })) {
        ForEach(folders.rows) { row in
          TreeRow(store: folders, row: row, isSelected: folders.selection == row.path)
            .tag(row.path)
        }
      }
      .onKeyPress(.rightArrow) { setSelection(open: true) }
      .onKeyPress(.leftArrow) { setSelection(open: false) }
    }
  }

  /// Arrow keys open and close the selected folder, as in Finder.
  private func setSelection(open: Bool) -> KeyPress.Result {
    guard let row = folders.rows.first(where: { $0.path == folders.selection }),
      row.isExpandable, row.isExpanded != open
    else { return .ignored }
    folders.send(.disclosureTapped(row.path))
    return .handled
  }

  private var noMatch: String {
    switch (folders.onlySweepable, folders.onlyOld) {
    case (true, true): "Nothing that can be swept is older than 30 days."
    case (true, false): "Nothing in this scan can be swept."
    default: "No folder here is older than 30 days."
    }
  }

  private func footer(_ unreadable: Int) -> some View {
    VStack(spacing: 0) {
      Divider()
      Text(
        unreadable == 1
          ? "1 folder couldn't be read, so it isn't counted."
          : "\(unreadable) folders couldn't be read, so they aren't counted."
      )
      .font(Typography.rowDetail)
      .foregroundStyle(Palette.secondaryText)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Spacing.large)
      .padding(.vertical, Spacing.small)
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
    var parts: [String] = []
    if let free = folders.freeBytes { parts.append("\(free.formatted(.byteCount(style: .file))) free") }
    if let sweepable = folders.sweepableBytes {
      parts.append("\(sweepable.formatted(.byteCount(style: .file))) can be swept")
    }
    return parts.isEmpty ? "Last scan" : parts.joined(separator: " · ")
  }

  private func details(_ scan: IndexedScan) -> String {
    let size = scan.totalBytes.formatted(.byteCount(style: .file))
    let when = scan.finishedAt.formatted(RelativeDate.style)
    let details = "\(size) scanned \(when)"
    return store.scanFailed ? "\(details) · last refresh failed" : details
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
        .accessibilityHidden(!row.isExpandable)
        .disabled(!row.isExpandable)

        FolderRow(
          name: row.name,
          owner: row.verdict.owner,
          lastUsed: row.lastUsed,
          sizeInBytes: row.sizeInBytes,
          status: status,
          summary: projectSummary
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
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
          Text("Official command")
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.secondaryText)
          Text(command)
            .font(Typography.rowDetail.monospaced())
            .textSelection(.enabled)
        }
      }
      HStack {
        Button("Reveal in Finder") { store.send(.revealTapped(row.url)) }
        Button("Copy Path") { store.send(.copyPathTapped(row.url)) }
      }
    }
    .padding(.leading, Spacing.xLarge)
    .padding(.bottom, Spacing.small)
  }

  /// "npm · project active 4 months ago · no uncommitted changes"
  private var projectSummary: String? {
    guard let project = row.project else { return nil }
    var parts = [row.verdict.owner ?? "Node.js"]
    if let lastActive = project.lastActive {
      parts.append("project active \(lastActive.formatted(RelativeDate.style))")
    }
    switch project.changes {
    case .none: parts.append("no uncommitted changes")
    case .uncommitted: parts.append("uncommitted changes")
    case .notTracked: parts.append("not in git")
    case .unknown: parts.append("changes not checked")
    }
    return parts.joined(separator: " · ")
  }

  private var status: SweepStatus {
    switch row.verdict.status {
    case .canSweep: .canSweep
    case .review: .review
    case .protected: .protected
    }
  }
}
