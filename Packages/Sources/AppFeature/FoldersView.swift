import CleanKit
import ComposableArchitecture
import DesignSystem
import RulesKit
import ScanKit
import SwiftUI

/// The last scan as a tree, in the order the person chose.
struct FoldersView: View {
  let store: StoreOf<AppFeature>
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var folders: StoreOf<FoldersFeature> {
    store.scope(state: \.folders, action: \.folders)
  }

  var body: some View {
    content
      .toolbar { tools }
      .onChange(of: reduceMotion, initial: true) {
        folders.send(.animationChanged(!reduceMotion))
      }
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
      .background {
        // On a view of its own: two sheets on one view don't both show.
        Color.clear.sheet(item: trashConfirmation) { confirmation in
          TrashConfirmationView(
            confirmation: confirmation,
            cancel: { folders.send(.trashCancelled) },
            confirm: { folders.send(.trashConfirmed) }
          )
        }
      }
      .alert(.foldersTrashFailedTitle, isPresented: isShowingTrashFailure, presenting: folders.trashFailure) { _ in
      } message: { refusal in
        Text(refusal.message)
      }
  }

  /// Closing the sheet any other way moves nothing.
  private var trashConfirmation: Binding<FoldersFeature.Confirmation?> {
    Binding(
      get: { folders.confirmation },
      set: { if $0 == nil, folders.confirmation != nil { folders.send(.trashCancelled) } }
    )
  }

  private var isShowingTrashFailure: Binding<Bool> {
    Binding(get: { folders.trashFailure != nil }, set: { if !$0 { folders.send(.trashFailureDismissed) } })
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
        if store.isScanning || store.refresh != nil {
          ActivityBanner(String(localized: .foldersScanUpdating))
        }
        header(scan)
        Divider()
        if store.scanFailed, !store.isScanning { failedRefresh(scan) }
        list
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        if folders.hiddenMatches > 0, !folders.rows.isEmpty { limitedMatches }
      }
      .searchable(
        text: Binding(get: { folders.query }, set: { folders.send(.queryChanged($0)) }),
        placement: .toolbar,
        prompt: Text(.foldersSearchPrompt)
      )
    } else if store.isScanning {
      FirstScanView(folders: store.progress?.foldersScanned ?? 0) {
        store.send(.cancelScanTapped)
      }
    } else {
      WelcomeView(
        scanFailed: store.scanFailed, isBroomHeld: store.isShowingAccessGuide,
        scan: { store.send(.scanButtonTapped) }, setUpAI: { store.send(.setUpAITapped) }
      )
    }
  }

  @ViewBuilder
  private var list: some View {
    if folders.rows.isEmpty, folders.isSearching {
      ProgressView(.foldersSweepableSearching)
    } else if folders.rows.isEmpty, folders.isFiltering || folders.nameSearch != nil {
      ContentUnavailableView {
        BroomLabel(Text(.foldersFilterNoMatchTitle))
      } description: {
        Text(noMatch)
      } actions: {
        if folders.isFiltering {
          Button(.foldersFilterNoMatchTurnOffButton) { folders.send(.filtersTurnedOff) }
        }
      }
    } else {
      List(selection: Binding(get: { folders.selection }, set: { folders.send(.rowSelected($0)) })) {
        ForEach(folders.rows) { row in
          TreeRow(
            store: folders, row: row, isSelected: folders.selection == row.path, isLimited: store.isLimitedMode,
            motion: motion
          )
            .tag(row.path)
            .rowReveal(row.motion, animation: motion)
            // Outside `rowReveal`: it reads the row's height, which drops a
            // row background set inside it.
            .softSelection(folders.selection == row.path)
        }
      }
      // Rows are only as tall as what they show, so one can shrink to nothing.
      .environment(\.defaultMinListRowHeight, 1)
      // Opening the details. Still with Reduce Motion.
      .animation(motion, value: folders.selection)
      .onKeyPress(.rightArrow) { setSelection(open: true) }
      .onKeyPress(.leftArrow) { setSelection(open: false) }
    }
  }

  private var motion: Animation? {
    reduceMotion ? nil : .easeOut(duration: FoldersFeature.motionDuration / .seconds(1))
  }

  /// Arrow keys open and close the selected folder, as in Finder.
  private func setSelection(open: Bool) -> KeyPress.Result {
    guard let row = folders.rows.first(where: { $0.path == folders.selection }),
      row.isExpandable, row.isExpanded != open
    else { return .ignored }
    folders.send(.disclosureTapped(row.path))
    return .handled
  }

  private var limitedMatches: some View {
    Text(.foldersSearchLimited(count: FoldersFeature.matchLimit))
      .font(Typography.rowDetail)
      .foregroundStyle(Palette.secondaryText)
      .frame(maxWidth: .infinity)
      .padding(Spacing.small)
  }

  private var noMatch: String {
    if let query = folders.nameSearch?.query {
      return folders.isFiltering
        ? String(localized: .foldersSearchNoMatchFiltered(query: query))
        : String(localized: .foldersSearchNoMatchDetail(query: query))
    }
    return switch (folders.onlySweepable, folders.onlyOld) {
    case (true, true): String(localized: .foldersFilterNoMatchSweepableAndOld)
    case (true, false): String(localized: .foldersFilterNoMatchSweepable)
    default: String(localized: .foldersFilterNoMatchOld)
    }
  }

  private func header(_ scan: IndexedScan) -> some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      HStack(spacing: Spacing.small) {
        headerCards(scan)
      }
      // All as tall as the tallest.
      .fixedSize(horizontal: false, vertical: true)
      if let growth = folders.growth, growth.grew.isEmpty { growthNothing(growth) }
    }
    .padding(Spacing.medium)
    .sheet(isPresented: growthListShown) { growthList }
  }

  @ViewBuilder
  private func headerCards(_ scan: IndexedScan) -> some View {
    let freeCard = SummaryCard(
      String(localized: .foldersHeaderFreeTitle), value: folders.freeBytes.map(size),
      systemImage: "internaldrive", tint: Palette.freeSpace
    )
    if folders.isSpaceExplanationOffered {
      Button {
        folders.send(.spaceExplanationPresented(true))
      } label: {
        freeCard
      }
      .buttonStyle(.plain)
      .help(String(localized: .foldersSpaceExplainLabel))
      .popover(
        isPresented: Binding(
          get: { folders.isExplainingSpace },
          set: { folders.send(.spaceExplanationPresented($0)) }
        )
      ) {
        SpaceAccountView(reading: folders.spaceReading, account: folders.spaceAccount)
      }
    } else {
      freeCard
    }
    SummaryCard(
      String(localized: .foldersHeaderSweepableTitle), value: folders.sweepableBytes.map(size),
      systemImage: "sparkles", tint: Palette.canSweep
    )
    SummaryCard(
      String(localized: .foldersHeaderScannedTitle), value: size(scan.totalBytes),
      detail: scan.updatedAt.formatted(RelativeDate.style),
      systemImage: "clock", tint: Palette.scannedSpace
    )
    if scan.unreadableCount > 0 { unreadCard(scan.unreadableCount) }
    if let growth = folders.growth { growthCard(growth) }
  }

  /// In the window's toolbar, so that the list keeps the room.
  @ToolbarContentBuilder
  private var tools: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Menu {
        Picker(
          .foldersSortMenu,
          selection: Binding(get: { folders.order }, set: { folders.send(.orderSelected($0)) })
        ) {
          Text(.foldersSortSize).tag(FoldersFeature.Order.size)
          Text(.foldersSortName).tag(FoldersFeature.Order.name)
          Text(.foldersSortLastUsed).tag(FoldersFeature.Order.lastUsed)
        }
        .pickerStyle(.inline)
      } label: {
        Label(.foldersSortMenu, systemImage: "arrow.up.arrow.down")
      }
      .help(.foldersSortMenu)
      .disabled(store.lastScan == nil)
    }
    ToolbarItem(placement: .primaryAction) {
      Menu {
        Toggle(
          .foldersFilterSweepableToggle,
          isOn: Binding(get: { folders.onlySweepable }, set: { folders.send(.onlySweepableToggled($0)) })
        )
        Toggle(
          .foldersFilterOldToggle,
          isOn: Binding(get: { folders.onlyOld }, set: { folders.send(.onlyOldToggled($0)) })
        )
      } label: {
        // Filled while something is hidden by it.
        Label(
          .foldersFilterMenu,
          systemImage: folders.isFiltering
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
        )
      }
      .help(.foldersFilterMenu)
      .accessibilityValue(folders.isFiltering ? Text(.foldersFilterStateOn) : Text(.foldersFilterStateOff))
      .disabled(store.lastScan == nil)
    }
    ToolbarItem(placement: .primaryAction) { scanAgain }
  }

  /// One button in both states: swapping it for a spinner shrinks the item.
  private var scanAgain: some View {
    let isUpdating = store.isScanning || store.refresh != nil
    let title: LocalizedStringResource = isUpdating ? .foldersScanRefreshing : .foldersScanAgainButton
    return Button {
      store.send(.scanButtonTapped)
    } label: {
      Label {
        Text(title)
      } icon: {
        // The hidden arrow holds the size under the spinner.
        Image(systemName: "arrow.clockwise")
          .opacity(isUpdating ? 0 : 1)
          .overlay {
            if isUpdating { ProgressView().controlSize(.small) }
          }
      }
    }
    .help(Text(title))
    .disabled(!store.canScanAgain)
  }

  /// In limited mode it leads to the access guide.
  @ViewBuilder
  private func unreadCard(_ count: Int) -> some View {
    if store.isLimitedMode {
      Button {
        store.send(.accessGuideTapped)
      } label: {
        SummaryCard(
          String(localized: .foldersSkippedTitle), value: count.formatted(),
          systemImage: "lock.shield", tint: Palette.review
        )
      }
      .buttonStyle(.plain)
      .help(.foldersSkippedNeedsAccess)
    } else {
      SummaryCard(
        String(localized: .foldersSkippedNotReadable), value: count.formatted(),
        systemImage: "eye.slash", tint: Palette.review
      )
    }
  }

  func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  /// The previous results stay on screen: this says how old they are.
  private func failedRefresh(_ scan: IndexedScan) -> some View {
    let when = scan.updatedAt.formatted(date: .abbreviated, time: .shortened)
    var text = AttributedString(String(localized: .foldersScanFailedTitle))
    text.inlinePresentationIntent = .stronglyEmphasized
    text += AttributedString(" " + String(localized: .foldersScanFailedDetail(date: when)))
    return HStack(spacing: Spacing.medium) {
      Image(systemName: "info.circle")
        .foregroundStyle(Palette.secondaryText)
        .accessibilityHidden(true)
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: Spacing.large)
      Button(.foldersScanRetryButton) { store.send(.scanButtonTapped) }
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
            // The arrow alone is too small to hit: a near miss selects the row.
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, Spacing.medium)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The larger target takes no more room.
        .padding(.horizontal, -Spacing.small)
        .padding(.vertical, -Spacing.medium)
        .accessibilityLabel(row.isExpanded ? .foldersRowCollapse(name: row.name) : .foldersRowExpand(name: row.name))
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
      if row.loadFailed {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
          Text(.foldersRowChildrenFailed)
            .foregroundStyle(.secondary)
          Button(.foldersScanRetryButton) { store.send(.retryLoadTapped(row.path)) }
            .buttonStyle(.link)
        }
        .font(.callout)
        // Under the name, past the arrow.
        .padding(.leading, Spacing.large + Spacing.xSmall)
        .padding(.top, Spacing.xSmall)
      }
      if row.isKept {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
          Text(.foldersRowKept)
            .foregroundStyle(.secondary)
          Button(.foldersRowSuggestAgainButton) { store.send(.suggestAgainTapped(row.path)) }
            .buttonStyle(.link)
        }
        .font(.callout)
        .padding(.leading, Spacing.large + Spacing.xSmall)
        .padding(.top, Spacing.xSmall)
      }
      Reveal(isOpen: isSelected, animation: motion) {
        FolderDetail(store: store, row: row, isSelected: isSelected)
          .padding(.top, Spacing.small)
      }
    }
    .treeIndent(row.depth)
  }

  /// Its size isn't known: say why instead of showing zero.
  private var unreadableSummary: String {
    // A library left unread on purpose, not for lack of access.
    if isMediaLibrary(row.path) { return String(localized: .foldersRowSizeNotMeasured) }
    let owner = row.verdict.owner ?? String(localized: .foldersRowOwnerUnknown)
    return isLimited
      ? String(localized: .foldersRowSkippedNeedsAccess(owner: owner))
      : String(localized: .foldersRowSkippedUnreadable(owner: owner))
  }

  /// "npm · project active 4 months ago · no uncommitted changes"
  private var projectSummary: String? {
    guard let changes = row.project?.changes ?? row.buildProject?.changes else { return nil }
    var parts = [row.verdict.owner ?? "Node.js"]
    if let lastActive = row.project?.lastActive ?? row.buildProject?.lastActive {
      parts.append(String(localized: .foldersRowProjectActive(date: lastActive.formatted(RelativeDate.style))))
    }
    switch changes {
    case .none: parts.append(String(localized: .foldersRowProjectClean))
    case .uncommitted: parts.append(String(localized: .foldersRowProjectDirty))
    case .notTracked: parts.append(String(localized: .foldersRowProjectNoGit))
    case .unknown: parts.append(String(localized: .foldersRowProjectUnchecked))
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
        CommandLine(
          command, label: .foldersDetailCommandLabel,
          note: command.contains("<") ? .foldersDetailCommandNote : nil
        ) { store.send(.copyCommandTapped(command)) }
      }
      if row.isUnreadable, isMediaLibrary(row.path) {
        Text(.foldersDetailMediaLibraryDetail)
          .detailStyle()
        Button(.foldersDetailMediaLibraryMeasureButton) { store.send(.measureLibrariesTapped) }
      }
      GuessSection(
        status: guessStatus,
        ask: { store.send(.guess(.askTapped)) },
        showSent: { openWindow(id: SentLogRootView.windowID) }
      )
      HStack {
        Button(.foldersDetailRevealButton) { store.send(.revealTapped(row.url)) }
        Button(.foldersDetailCopyPathButton) { store.send(.copyPathTapped(row.url)) }
      }
      if isSelected {
        RemovalSection(
          removal: store.removal?.path == row.path ? store.removal : nil,
          isMoving: store.trashing != nil,
          trash: { store.send(.trashTapped) },
          checkAgain: { store.send(.checkAgainTapped) }
        )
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
