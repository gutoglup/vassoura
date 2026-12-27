import CleanKit
import ComposableArchitecture
import DesignSystem
import RulesKit
import ScanKit
import SwiftUI

/// The last scan as a tree sorted by size.
struct FoldersView: View {
  let store: StoreOf<AppFeature>
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var folders: StoreOf<FoldersFeature> {
    store.scope(state: \.folders, action: \.folders)
  }

  var body: some View {
    content
      .onChange(of: store.lastScan?.updatedAt, initial: true) {
        folders.send(.scanChanged)
      }
      .sheet(item: confirmation) { confirmation in
        SendConfirmationView(
          confirmation: confirmation,
          send: { folders.send(.guess(.sendTapped)) },
          dontSend: { folders.send(.guess(.dontSendTapped)) }
        )
      }
  }

  /// Closing the sheet any other way sends nothing.
  private var confirmation: Binding<GuessFeature.Confirmation?> {
    Binding(
      get: { folders.guess.confirmation },
      set: { if $0 == nil, folders.guess.confirmation != nil { folders.send(.guess(.dontSendTapped)) } }
    )
  }

  @ViewBuilder
  private var content: some View {
    if let scan = store.lastScan {
      VStack(spacing: 0) {
        header(scan)
        Divider()
        if store.scanFailed, !store.isScanning { failedRefresh(scan) }
        list
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    } else if store.isScanning {
      FirstScanView(folders: store.progress?.foldersScanned ?? 0) {
        store.send(.cancelScanTapped)
      }
    } else {
      WelcomeView(scanFailed: store.scanFailed, isBroomHeld: store.isShowingAccessGuide) {
        store.send(.scanButtonTapped)
      }
    }
  }

  @ViewBuilder
  private var list: some View {
    if folders.rows.isEmpty, folders.isSearching {
      ProgressView("Looking for what can be swept…")
    } else if folders.rows.isEmpty, folders.isFiltering {
      ContentUnavailableView {
        BroomLabel(Text("Nothing matches"))
      } description: {
        Text(noMatch)
      } actions: {
        Button("Turn Off Filters") { folders.send(.filtersTurnedOff) }
      }
    } else {
      List(selection: Binding(get: { folders.selection }, set: { folders.send(.rowSelected($0)) })) {
        ForEach(folders.rows) { row in
          TreeRow(
            store: folders, row: row, isSelected: folders.selection == row.path, isLimited: store.isLimitedMode,
            motion: motion
          )
            .tag(row.path)
        }
      }
      // Opening a folder and its details. Still with Reduce Motion.
      .animation(motion, value: folders.rows.map(\.id))
      .animation(motion, value: folders.selection)
      .onKeyPress(.rightArrow) { setSelection(open: true) }
      .onKeyPress(.leftArrow) { setSelection(open: false) }
    }
  }

  private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.18) }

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
    case (true, true): String(localized: "Nothing that can be swept is older than 30 days.")
    case (true, false): String(localized: "Nothing in this scan can be swept.")
    default: String(localized: "No folder here is older than 30 days.")
    }
  }

  private func header(_ scan: IndexedScan) -> some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
      HStack(spacing: Spacing.medium) {
        Heading(summary(scan), subtitle: details(scan))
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
    if let free = folders.freeBytes { parts.append(String(localized: """
      \(free.formatted(.byteCount(style: .file))) free
      """)) }
    if let sweepable = folders.sweepableBytes {
      parts.append(String(localized: "\(sweepable.formatted(.byteCount(style: .file))) can be swept"))
    }
    return parts.isEmpty ? String(localized: "Last scan") : parts.joined(separator: " · ")
  }

  private func details(_ scan: IndexedScan) -> String {
    let size = scan.totalBytes.formatted(.byteCount(style: .file))
    let when = scan.updatedAt.formatted(RelativeDate.style)
    let scanned = String(localized: "\(size) scanned \(when)")
    guard let skipped = skipped(scan.unreadableCount) else { return scanned }
    return "\(scanned) · \(skipped)"
  }

  private func skipped(_ count: Int) -> String? {
    guard count > 0 else { return nil }
    if store.isLimitedMode {
      return count == 1
        ? String(localized: "1 folder skipped")
        : String(localized: "\(count) folders skipped")
    }
    return count == 1
      ? String(localized: "1 folder not readable")
      : String(localized: "\(count) folders not readable")
  }

  /// The previous results stay on screen: this says how old they are.
  private func failedRefresh(_ scan: IndexedScan) -> some View {
    let when = scan.updatedAt.formatted(date: .abbreviated, time: .shortened)
    var text = AttributedString(String(localized: "The last refresh didn't finish."))
    text.inlinePresentationIntent = .stronglyEmphasized
    text += AttributedString(" " + String(localized: "These are the results from \(when)."))
    return HStack(spacing: Spacing.medium) {
      Image(systemName: "info.circle")
        .foregroundStyle(Palette.secondaryText)
        .accessibilityHidden(true)
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: Spacing.large)
      Button("Try Again") { store.send(.scanButtonTapped) }
    }
    .padding(Spacing.medium)
    .background(Palette.secondaryText.opacity(0.08), in: RoundedRectangle(cornerRadius: Spacing.small))
    .padding([.horizontal, .top], Spacing.medium)
  }
}

private struct TreeRow: View {
  let store: StoreOf<FoldersFeature>
  let row: FoldersFeature.Row
  let isSelected: Bool
  let isLimited: Bool
  let motion: Animation?

  var body: some View {
    // No spacing: the detail brings its own, so a closed one takes no room.
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
        Button {
          store.send(.disclosureTapped(row.path))
        } label: {
          Image(systemName: "chevron.right")
            .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
            .animation(motion, value: row.isExpanded)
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
          sizeInBytes: row.isUnreadable ? nil : row.sizeInBytes,
          status: status,
          summary: row.isUnreadable ? unreadableSummary : projectSummary
        )
      }
      Reveal(isOpen: isSelected, animation: motion) {
        FolderDetail(store: store, row: row, isSelected: isSelected)
          .padding(.top, Spacing.small)
      }
    }
    .treeIndent(row.depth)
    .softSelection(isSelected)
  }

  /// Its size isn't known: say why instead of showing zero.
  private var unreadableSummary: String {
    let owner = row.verdict.owner ?? String(localized: "Unknown origin")
    return isLimited
      ? String(localized: "\(owner) · skipped, needs Full Disk Access")
      : String(localized: "\(owner) · couldn't be read")
  }

  /// "npm · project active 4 months ago · no uncommitted changes"
  private var projectSummary: String? {
    guard let project = row.project else { return nil }
    var parts = [row.verdict.owner ?? "Node.js"]
    if let lastActive = project.lastActive {
      parts.append(String(localized: "project active \(lastActive.formatted(RelativeDate.style))"))
    }
    switch project.changes {
    case .none: parts.append(String(localized: "no uncommitted changes"))
    case .uncommitted: parts.append(String(localized: "uncommitted changes"))
    case .notTracked: parts.append(String(localized: "not in git"))
    case .unknown: parts.append(String(localized: "changes not checked"))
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

/// What opens under the selected folder: why it has its status, and what can
/// be done with it without removing anything.
private struct FolderDetail: View {
  let store: StoreOf<FoldersFeature>
  let row: FoldersFeature.Row
  let isSelected: Bool
  @Environment(\.openWindow) private var openWindow
  /// The guess as it was while this row was selected. The store moves on to the
  /// next folder while this one is still closing.
  @State private var lastGuess = GuessFeature.Status.hidden

  private var guessStatus: GuessFeature.Status { isSelected ? store.guess.status : lastGuess }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      Text(row.verdict.explanation)
        .font(Typography.rowDetail)
      if let command = commandToType {
        CommandLine(command: command) { store.send(.copyCommandTapped(command)) }
      }
      GuessSection(
        status: guessStatus,
        ask: { store.send(.guess(.askTapped)) },
        showSent: { openWindow(id: SentLogRootView.windowID) }
      )
      HStack {
        Button("Reveal in Finder") { store.send(.revealTapped(row.url)) }
        Button("Copy Path") { store.send(.copyPathTapped(row.url)) }
      }
    }
    .padding(.leading, Spacing.xLarge)
    .padding(.bottom, Spacing.small)
    .onChange(of: store.guess.status, initial: true) {
      if isSelected { lastGuess = store.guess.status }
    }
  }

  /// What the person would type: Docker is left to ask before pruning.
  private var commandToType: String? {
    OfficialCommand.forRule(row.verdict.ruleID)?.lineToType ?? row.verdict.command
  }
}

/// A command to run in Terminal, with a button that copies it.
struct CommandLine: View {
  let command: String
  let copy: () -> Void
  @State private var copies = 0
  @State private var isCopied = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
        Text("Official command")
          .detailStyle()
        Text(command)
          .font(Typography.command)
          .textSelection(.enabled)
        Button {
          copy()
          copies += 1
        } label: {
          Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
            .frame(width: Spacing.large)
        }
        .buttonStyle(.borderless)
        .help("Copy Command")
        .accessibilityLabel("Copy Command")
        if isCopied {
          Text("Copied").detailStyle()
        }
      }
      if command.contains("<") {
        Text("Replace the part in angle brackets before running it.")
          .detailStyle()
      }
    }
    .task(id: copies) {
      guard copies > 0 else { return }
      isCopied = true
      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled { isCopied = false }
    }
  }
}
