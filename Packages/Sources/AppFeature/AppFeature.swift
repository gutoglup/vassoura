import ComposableArchitecture
import DiskAccessKit
import FolderAccessKit
import Foundation
import LogKit
import RulesKit
import ScanKit

/// The root of the app: one window with Folders, Sweep and History, and the
/// Full Disk Access check that decides between full and limited mode.
@Reducer
public struct AppFeature: Sendable {
  @ObservableState
  public struct State: Equatable {
    public var section: Section
    public var diskAccess: DiskAccessStatus
    public var folders = FoldersFeature.State()
    public var sweep = SweepFeature.State()
    public var history = HistoryFeature.State()
    /// The setup of folder access, while it is open.
    @Presents public var folderAccess: FolderAccessFeature.State?
    /// The last finished scan, from the index or from this run.
    public var lastScan: IndexedScan? {
      get { folders.scan }
      set {
        folders.scan = newValue
        sweep.scan = newValue
      }
    }
    public var hasLoadedIndex = false
    public var isScanning = false
    public var progress: ScanProgress?
    /// What is being read again after a cleanup, until it is up to date.
    public var refresh: Refresh?
    public var scanFailed = false
    /// The steps to turn on Full Disk Access.
    public var isShowingAccessGuide = false
    /// The optional step of the first run.
    @Presents public var aiSetup: AISettingsFeature.State?
    /// The App Store edition: Full Disk Access doesn't exist there.
    public var isSandboxed = false

    public init(section: Section = .folders, diskAccess: DiskAccessStatus = .unknown) {
      self.section = section
      self.diskAccess = diskAccess
    }

    /// Space in what can be swept, or `nil` while it isn't known.
    public var sweepableBytes: Int64? {
      guard lastScan != nil, !sweep.isSearching else { return nil }
      return sweep.items.filter { $0.verdict.status == .canSweep }.reduce(0) { $0 + $1.sizeInBytes }
    }

    /// What the Sweep screen is waiting for. macOS may ask for access to a
    /// folder meanwhile, so the screen has to say that something is going on.
    public var sweepActivity: SweepActivity? {
      if isScanning { return .scanning }
      if refresh != nil { return .updating }
      // Between the end of a scan and the start of the search nothing is found yet.
      let isDue = lastScan != nil && sweep.searchedScan != lastScan?.updatedAt
      return sweep.isSearching || isDue ? .searching : nil
    }

    /// Another section would take away the sheet or alert that waits for an answer.
    public var canSwitchSection: Bool { !isAwaitingAnswer }

    /// False before the first scan, which is asked for on screen, and while
    /// the folders are being read or cleaned.
    public var canScanAgain: Bool {
      if case .cleaning = sweep.phase { return false }
      return lastScan != nil && !isScanning && refresh == nil && !isAwaitingAnswer
    }

    /// True while a sheet or an alert is on screen. Only the section on screen
    /// counts: what another one holds isn't shown.
    private var isAwaitingAnswer: Bool {
      if folderAccess != nil || aiSetup != nil || isShowingAccessGuide { return true }
      switch section {
      case .folders:
        return folders.confirmation != nil || folders.guess.confirmation != nil || folders.trashFailure != nil
      case .sweep:
        return sweep.review != nil
      case .history:
        return history.export != nil
      }
    }

    /// True when the app should explain that some folders can't be read.
    public var isLimitedMode: Bool { diskAccess == .limited && !isSandboxed }
  }

  public struct Refresh: Equatable, Sendable {
    /// Cleaned folders, as names from the scan root.
    public var folders: Set<[String]> = []
    public var movedToTrash = false
    /// A full scan was cut short by the cleanup, and still has to run.
    public var needsFullScan = false
  }

  public enum SweepActivity: Equatable, Sendable {
    case scanning
    case updating
    case searching
  }

  public enum Section: String, CaseIterable, Identifiable, Sendable {
    case folders
    case sweep
    case history

    public var id: Self { self }

    public var title: String {
      switch self {
      case .folders: String(localized: .appSectionFolders)
      case .sweep: String(localized: .appSectionSweep)
      case .history: String(localized: .appSectionHistory)
      }
    }
  }

  public enum Action: Equatable {
    case onAppear
    /// The window came back to the front, for example after the person
    /// changed Full Disk Access in System Settings.
    case becameActive
    case diskAccessChecked(DiskAccessStatus)
    case openDiskAccessSettingsTapped
    case accessGuideTapped
    case setUpAITapped
    case aiSetup(PresentationAction<AISettingsFeature.Action>)
    /// "Not Now", or the sheet closed.
    case accessGuideDismissed
    case cancelScanTapped
    case sectionSelected(Section)
    /// A vassoura:// link, for example from the widget.
    case openedURL(URL)
    case indexLoaded(IndexedScan?)
    case scanButtonTapped
    case scanProgressed(ScanProgress)
    case scanSaved(IndexedScan?)
    case scanFailed
    case indexUpdated(IndexedScan?)
    case fullScanNeeded
    case refreshFinished
    case folders(FoldersFeature.Action)
    case sweep(SweepFeature.Action)
    case history(HistoryFeature.Action)
    case folderAccess(PresentationAction<FolderAccessFeature.Action>)
  }

  enum CancelID { case scan, refresh, search }

  @Dependency(\.diskAccess) var diskAccess
  @Dependency(\.scanClient) var scanClient
  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.fileEvents) var fileEvents
  @Dependency(\.date) var date
  @Dependency(\.scanHistory) var scanHistory
  @Dependency(\.folderAccess) var folderAccess
  @Dependency(\.homeFolder) var homeFolder
  @Dependency(\.volume) var volume
  @Dependency(\.widgetSummary) var widgetSummary

  public init() {}

  public var body: some ReducerOf<Self> {
    Scope(state: \.folders, action: \.folders) {
      FoldersFeature()
    }
    Scope(state: \.sweep, action: \.sweep) {
      SweepFeature()
    }
    Scope(state: \.history, action: \.history) {
      HistoryFeature()
    }
    Reduce { state, action in
      switch action {
      case .onAppear:
        guard !state.hasLoadedIndex else { return .none }
        state.hasLoadedIndex = true
        // Only the sandboxed edition needs it: the other has Full Disk Access.
        @Shared(.appStorage("folderAccessSetUp")) var isSetUp = false
        state.isSandboxed = folderAccess.isSandboxed()
        if state.isSandboxed, !isSetUp {
          state.folderAccess = FolderAccessFeature.State()
        }
        // Before anything reads the folders.
        if state.isSandboxed { _ = folderAccess.open() }
        return .run { [diskAccess, scanIndex] send in
          await send(.diskAccessChecked(diskAccess.status()))
          // An index that can't be read is the same as no index: scan again.
          do {
            await send(.indexLoaded(try await scanIndex.load()))
          } catch {
            ModuleLog.app.failure("The stored scan couldn't be loaded", error)
            await send(.indexLoaded(nil))
          }
        }

      case .becameActive:
        // A Shortcuts action may have asked for a screen or a scan while the app was closed.
        @Shared(.appStorage(ShortcutRequest.storageKey)) var shortcutRequest = ""
        let request = ShortcutRequest(rawValue: shortcutRequest)
        $shortcutRequest.withLock { $0 = "" }
        if request == .sweep { state.section = .sweep }
        return .merge(
          .run { [diskAccess] send in
            await send(.diskAccessChecked(diskAccess.status()))
          },
          updateScan(state),
          request == .scan ? .send(.scanButtonTapped) : .none
        )

      case let .diskAccessChecked(status):
        state.diskAccess = status
        // Nothing left to explain once access is there.
        if status == .granted { state.isShowingAccessGuide = false }
        return .none

      case .openDiskAccessSettingsTapped:
        return .run { [diskAccess] _ in
          await diskAccess.openSettings()
        }

      case .folders(.measureLibrariesTapped):
        @Shared(.appStorage("measuresMediaLibraries")) var isAskedFor = false
        $isAskedFor.withLock { $0 = true }
        return startScan(&state)

      case .setUpAITapped:
        state.aiSetup = AISettingsFeature.State()
        return .none

      case .aiSetup:
        return .none

      case .accessGuideTapped:
        state.isShowingAccessGuide = true
        return .none

      case .accessGuideDismissed:
        state.isShowingAccessGuide = false
        return .none

      case .cancelScanTapped:
        state.isScanning = false
        state.progress = nil
        return .cancel(id: CancelID.scan)

      case let .sectionSelected(section):
        state.section = section
        return .none

      case let .openedURL(url):
        if let section = WidgetLink.section(for: url) { state.section = section }
        return .none

      case let .indexLoaded(scan):
        state.lastScan = scan
        // Refresh in the background. The first scan waits for the person to
        // ask, so macOS doesn't prompt for folders as soon as the app opens.
        return updateScan(state)

      case let .indexUpdated(scan):
        state.lastScan = scan
        return .none

      case .fullScanNeeded:
        return startScan(&state)

      case .scanButtonTapped:
        return startScan(&state)

      case let .scanProgressed(progress):
        state.progress = progress
        return .none

      case let .scanSaved(scan):
        state.lastScan = scan
        state.isScanning = false
        state.progress = nil
        return refreshHistory(state)

      case .scanFailed:
        state.scanFailed = true
        state.isScanning = false
        state.progress = nil
        return .none

      case let .sweep(.delegate(.cleaned(folders, movedToTrash))):
        return refreshCleaned(&state, folders: folders, movedToTrash: movedToTrash)

      case let .sweep(.delegate(.restored(folders))):
        return refreshCleaned(&state, folders: folders, movedToTrash: false)

      case let .history(.delegate(.restored(paths))):
        // History keeps full paths; the scan keeps components below its root.
        guard let root = state.lastScan?.root.pathComponents else { return .none }
        let folders = paths.compactMap { path -> [String]? in
          let components = URL(filePath: path).pathComponents
          guard components.count > root.count, components.starts(with: root) else { return nil }
          return Array(components.dropFirst(root.count))
        }
        guard !folders.isEmpty else { return .none }
        return refreshCleaned(&state, folders: folders, movedToTrash: false)

      case let .folders(.delegate(.trashed(path))):
        state.sweep.forget(path)
        return refreshCleaned(&state, folders: [path], movedToTrash: true)

      case .refreshFinished:
        state.refresh = nil
        return .none

      // Whichever screen notices a new scan first, the search is for both.
      case .folders(.scanChanged), .sweep(.scanChanged):
        return searchIfDue(&state)

      case .sweep(.searchFinished):
        return recordSweepable(state)

      case .history(.delegate(.scanRequested)):
        state.section = .folders
        return startScan(&state)

      case .folderAccess(.dismiss):
        // Asked once; Settings keeps it at hand.
        @Shared(.appStorage("folderAccessSetUp")) var isSetUp = false
        $isSetUp.withLock { $0 = true }
        return .none

      case .folders, .sweep, .history, .folderAccess:
        return .none
      }
    }
    .ifLet(\.$folderAccess, action: \.folderAccess) {
      FolderAccessFeature()
    }
    .ifLet(\.$aiSetup, action: \.aiSetup) {
      AISettingsFeature()
    }
  }

  private func refreshHistory(_ state: State) -> Effect<Action> {
    state.section == .history ? .send(.history(.appeared)) : .none
  }

  /// The history shows what could be swept after each scan.
  private func recordSweepable(_ state: State) -> Effect<Action> {
    // After an update the totals in the history are older than what is swept.
    guard let scan = state.sweep.scan, scan.updatedAt == scan.finishedAt else { return .none }
    let bytes = state.sweep.items.filter { $0.verdict.status == .canSweep }.reduce(0) { $0 + $1.sizeInBytes }
    let limit = WidgetSummaryLimit.chosen
    return .run { [scanHistory, widgetSummary, volume] _ in
      do {
        try await scanHistory.setSweepable(bytes, scan.finishedAt)
      } catch {
        ModuleLog.app.failure("The sweepable total couldn't be saved", error)
      }
      // The widget shows the same figures, and the date they were measured.
      if let free = volume.freeBytes(HomeFolder.real) {
        do {
          try widgetSummary.write(
            WidgetSummary.measured(
              freeBytes: free, sweepableBytes: bytes, scanDate: scan.finishedAt, limitGB: limit
            )
          )
        } catch {
          ModuleLog.app.failure("The widget summary couldn't be saved", error)
        }
      }
    }
  }

  /// Reads again only what changed since the stored scan. A full scan
  /// cancels this, and replaces whatever it did.
  private func updateScan(_ state: State) -> Effect<Action> {
    guard let root = state.lastScan?.root, !state.isScanning else { return .none }
    // What is being cleaned is scanned again when it ends.
    if case .cleaning = state.sweep.phase { return .none }
    // The refresh after a cleanup reads the changes itself.
    guard state.refresh == nil else { return .none }
    return .run { [self] send in
      guard let cursor = try await scanIndex.cursor() else {
        // Without a complete list of changes, only a full scan is right.
        try Task.checkCancellation()
        await send(.fullScanNeeded)
        return
      }
      try await readChanges(below: root, since: cursor, send)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The stored scan couldn't be updated", error)
      await send(.fullScanNeeded)
    }
    .cancellable(id: CancelID.scan, cancelInFlight: true)
  }
}

/// Reading the disk from the start.
extension AppFeature {
  /// What a full scan reads, or `nil` if the sandbox allows none of it.
  private func scanRequest(_ state: State) -> ScanRequest? {
    // With Full Disk Access nothing is asked, so everything is measured.
    // Asking to measure the libraries is accepting the question too.
    @Shared(.appStorage("measuresMediaLibraries")) var isAskedFor = false
    let lacksAccess = state.diskAccess != .granted && !isAskedFor
    guard state.isSandboxed else {
      return ScanRequest(root: state.lastScan?.root ?? homeFolder(), skipsMediaLibraries: lacksAccess)
    }
    let home = homeFolder()
    let names = home.standardizedFileURL.pathComponents
    let granted = folderAccess.open().filter { $0.standardizedFileURL.pathComponents.starts(with: names) }
    guard !granted.isEmpty else { return nil }
    let isWhole = granted.contains { $0.standardizedFileURL.pathComponents == names }
    // Choosing Pictures itself is asking for it to be measured.
    let pictures = ScanRequest.picturesFolder(in: home).standardizedFileURL.pathComponents
    let choseSo = granted.contains { $0.standardizedFileURL.pathComponents == pictures }
    return ScanRequest(
      root: home, onlyFolders: isWhole ? nil : granted, skipsMediaLibraries: lacksAccess && !choseSo
    )
  }

  private func startScan(_ state: inout State) -> Effect<Action> {
    guard !state.isScanning else { return .none }
    guard let request = scanRequest(state) else {
      // Nothing may be read yet: ask, instead of failing.
      state.folderAccess = FolderAccessFeature.State()
      return .none
    }
    state.isScanning = true
    state.scanFailed = false
    let access = ScanAccess(state.diskAccess)
    return .run { [scanClient, scanIndex, scanHistory, fileEvents, date] send in
      // Taken before reading, so that what changes during the scan is read again.
      // With part of the home folder, the history can't say what an update needs.
      let cursor = request.onlyFolders == nil ? await fileEvents.cursor(request.root) : nil
      for try await event in scanClient.scan(request) {
        switch event {
        case .progress(let progress):
          await send(.scanProgressed(progress))
        case .finished(let result):
          let finishedAt = date.now
          try await scanIndex.save(result, finishedAt, cursor)
          // A history that can't be written doesn't fail the scan.
          do {
            try await scanHistory.record(result, finishedAt, access)
          } catch {
            ModuleLog.app.failure("The scan couldn't be added to the history", error)
          }
          await send(.scanSaved(try await scanIndex.load()))
        }
      }
    } catch: { error, send in
      ModuleLog.app.failure("The scan failed", error)
      await send(.scanFailed)
    }
    .cancellable(id: CancelID.scan, cancelInFlight: true)
  }
}

extension ScanAccess {
  /// What the scan can be compared by: the access Vassoura had when it ran.
  init(_ status: DiskAccessStatus) {
    switch status {
    case .unknown: self = .unknown
    case .granted: self = .granted
    case .limited: self = .limited
    }
  }
}
