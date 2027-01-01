@testable import AppFeature
import CleanKit
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

@MainActor
@Suite("SweepFeature")
struct SweepFeatureTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)
  private let derived = ["DerivedData"]
  private let archives = ["Archives"]
  private let brew = ["Homebrew"]

  private var scan: IndexedScan {
    IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: now, totalBytes: 100, unreadableCount: 0, folders: []
    )
  }

  nonisolated private static func verdict(_ url: URL) -> FolderVerdict {
    func rule(_ status: FolderVerdict.Status, _ id: String, userData: Bool = false) -> FolderVerdict {
      FolderVerdict(status: status, owner: "Tests", explanation: "A test folder.", ruleID: id, isUserData: userData)
    }
    return switch url.lastPathComponent {
    case "DerivedData": rule(.canSweep, "xcode.derived-data")
    case "Archives": rule(.review, "xcode.archives")
    case "Homebrew": rule(.canSweep, "homebrew.cache")
    case "avd": rule(.review, "android.avd", userData: true)
    case "Docker": rule(.review, "docker.data", userData: true)
    case "Documents": rule(.protected, "user.documents", userData: true)
    default: .unrecognized
    }
  }

  private var usual: [(path: [String], bytes: Int64)] {
    [(derived, 30), (archives, 20), (brew, 10)]
  }

  /// Records what is asked to be cleaned, and answers with what `refusal` says.
  private func cleaning(
    _ asked: LockIsolated<[CleanItem]>,
    refusing refusal: @escaping @Sendable (CleanItem) -> CleanRefusal? = { _ in nil }
  ) -> @Sendable ([CleanItem]) -> AsyncStream<CleanOutcome> {
    { items in
      asked.withValue { $0 += items }
      return AsyncStream { continuation in
        for item in items { continuation.yield(CleanOutcome(item: item, trashedBytes: 1, refusal: refusal(item))) }
        continuation.finish()
      }
    }
  }

  @Test func onlyCanSweepStartsSelected() async {
    let store = await store(usual + [(["avd"], 5), (["Documents"], 50), (["Projects"], 70)])

    // Virtual devices have no command and Documents is protected: never offered.
    #expect(store.state.items.map(\.path).sorted { $0[0] < $1[0] } == [archives, derived, brew])
    #expect(store.state.selected.map(\.id) == [derived, brew])
    #expect(store.state.selected.map(\.method) == [.trash, .officialCommand])
  }

  @Test func suggestsProjectPackagesOnlyWhenTheProjectIsQuietAndClean() async {
    let quiet = NodeProject(packageManager: .npm, lastActive: .distantPast, changes: .none)
    var dirty = quiet
    dirty.changes = .uncommitted
    let store = await store([(["a", "node_modules"], 5), (["b", "node_modules"], 4)]) {
      $0.nodeProjects.inspect = { [dirty] url in url.path.contains("/a/") ? quiet : dirty }
    }

    #expect(store.state.items.map(\.name) == ["a/node_modules"])
  }

  @Test func suggestsBuildFoldersByProjectNameOnlyWhenTheProjectIsQuietAndClean() async throws {
    let quiet = BuildProject(tool: .xcode, name: "a/build", lastActive: .distantPast, changes: .none)
    var dirty = quiet
    dirty.changes = .uncommitted
    var active = quiet
    active.lastActive = now
    let store = await store([(["a", "build"], 5), (["b", "build"], 4), (["c", "build"], 3), (["d", "build"], 2)]) {
      // "d/build" is only called build: nothing inside says it is one.
      $0.buildFolders.recognize = { url in url.path.contains("/d/") ? nil : .xcode }
      $0.buildFolders.inspect = { [dirty, active] url in
        url.path.contains("/a/") ? quiet : url.path.contains("/b/") ? dirty : active
      }
      $0.cleaner.appCheck = { { _ in "Xcode" } }
    }

    let item = try #require(store.state.items.first)
    #expect(store.state.items.map(\.name) == ["a/build"])
    #expect(item.sizeInBytes == 5)
    #expect(item.methods == [.trash, .deletePermanently])
    #expect(store.state.blocked[item.path] == "Xcode")
    #expect(store.state.selected.isEmpty)
  }

  @Test func neverCleansBeforeTheReviewIsConfirmed() async {
    // `clean` is left unimplemented: calling it would fail the test.
    let store = await store(usual)

    await store.send(.simulateTapped) { $0.phase = .simulation }
    await store.send(.reviewTapped)
    await store.send(.reviewCancelled) { $0.review = nil }
    await store.send(.confirmTapped)
    await store.finish()
  }

  @Test func cleansExactlyWhatWasReviewed() async {
    let asked = LockIsolated<[CleanItem]>([])
    let store = await store(usual)
    store.dependencies.cleaner.clean = cleaning(asked)

    await store.send(.methodChosen(derived, .deletePermanently))
    await store.send(.reviewTapped)
    // Ticked after the review: not part of it.
    await store.send(.itemToggled(archives, true))
    await store.send(.confirmTapped)
    await store.receive(\.delegate.cleaned)

    #expect(asked.value.map(\.folder.lastPathComponent) == ["DerivedData", "Homebrew"])
    #expect(asked.value.map(\.method) == [.deletePermanently, .officialCommand])
    #expect(asked.value.map(\.offeredAs) == [.canSweep, .canSweep])
    #expect(store.state.items.map(\.path) == [archives])
  }

  @Test func stopLetsTheCurrentItemFinishAndStartsNoOther() async {
    let asked = LockIsolated<[CleanItem]>([])
    let current = AsyncStream.makeStream(of: CleanOutcome.self)
    let store = await store(usual)
    store.dependencies.cleaner.clean = { items in
      asked.withValue { $0 += items }
      return current.stream
    }

    await store.send(.reviewTapped)
    await store.send(.confirmTapped)
    await store.send(.stopTapped)
    current.continuation.yield(CleanOutcome(item: asked.value[0]))
    current.continuation.finish()
    await store.receive(\.itemCleaned)

    #expect(asked.value.count == 1)
    guard case let .result(run) = store.state.phase else {
      Issue.record("No result")
      return
    }
    #expect(run.notStarted == 1)
  }

  @Test func stopEndsTheCommandInProgress() async {
    let asked = LockIsolated<[CleanItem]>([])
    let stops = LockIsolated(0)
    let current = AsyncStream.makeStream(of: CleanOutcome.self)
    let store = await store(usual)
    store.dependencies.cleaner.clean = { items in
      asked.withValue { $0 += items }
      return current.stream
    }
    store.dependencies.cleaner.stopCommand = { stops.withValue { $0 += 1 } }

    await store.send(.methodChosen(derived, .deletePermanently))
    await store.send(.itemToggled(derived, false))
    await store.send(.reviewTapped)
    await store.send(.confirmTapped)
    #expect(store.state.phase != .list)
    await store.send(.stopTapped)
    current.continuation.yield(CleanOutcome(item: asked.value[0], refusal: .commandStopped("brew")))
    current.continuation.finish()
    await store.receive(\.itemCleaned)
    await store.finish()

    #expect(asked.value.map(\.method) == [.officialCommand])
    #expect(stops.value == 1)
  }

  @Test func timesEachItemFromWhenItStarts() async {
    let outcomes = AsyncStream.makeStream(of: CleanOutcome.self)
    let asked = LockIsolated<[CleanItem]>([])
    let store = await store(usual)
    store.dependencies.cleaner.clean = { items in
      asked.withValue { $0 += items }
      return outcomes.stream
    }
    func started() -> Date? {
      guard case let .cleaning(run) = store.state.phase else { return nil }
      return run.currentStarted
    }

    await store.send(.reviewTapped)
    await store.send(.confirmTapped)
    #expect(started() == now)

    store.dependencies.date = .constant(now + 90)
    outcomes.continuation.yield(CleanOutcome(item: asked.value[0]))
    await store.receive(\.itemCleaned)
    #expect(started() == now + 90)

    outcomes.continuation.finish()
    await store.finish()
  }

  @Test func offersToTryAgainWhatFailed() async {
    let asked = LockIsolated<[CleanItem]>([])
    let store = await store(usual)
    store.dependencies.cleaner.clean = cleaning(asked) { $0.method == .trash ? .missing : nil }
    await store.send(.reviewTapped)
    await store.send(.confirmTapped)
    await store.finish()
    await store.skipReceivedActions()

    store.dependencies.cleaner.clean = cleaning(asked)
    await store.send(.retryTapped(derived))
    await store.receive(\.itemCleaned)

    #expect(asked.value.map(\.folder.lastPathComponent) == ["DerivedData", "Homebrew", "DerivedData"])
    guard case let .result(run) = store.state.phase else {
      Issue.record("No result")
      return
    }
    #expect(run.failed.isEmpty)
    #expect(run.cleaned.count == 2)
  }

  @Test func neverCleansWhatARunningAppBlocks() async {
    let running = LockIsolated(true)
    let store = await store(usual) {
      $0.cleaner.appCheck = {
        { url in running.value && url.lastPathComponent == "DerivedData" ? "Xcode" : nil }
      }
    }
    #expect(store.state.selected.map(\.id) == [brew])
    await store.send(.itemToggled(derived, true))
    #expect(store.state.selected.map(\.id) == [brew])

    running.setValue(false)
    await store.send(.retryBlockedTapped(derived))
    await store.receive(\.blockedChecked)
    #expect(store.state.selected.map(\.id) == [derived, brew])
  }

  @Test func checksWhatIsRunningOncePerRefresh() async {
    let checks = LockIsolated(0)
    let quiet = NodeProject(packageManager: .npm, lastActive: .distantPast, changes: .none)
    let projects = [(path: ["a", "node_modules"], bytes: Int64(5)), (path: ["b", "node_modules"], bytes: Int64(4))]
    let store = await store(usual + projects) {
      $0.nodeProjects.inspect = { _ in quiet }
      $0.cleaner.appCheck = {
        checks.withValue { $0 += 1 }
        return { _ in nil }
      }
    }
    #expect(store.state.items.count == 5)
    #expect(checks.value == 1)

    await store.send(.appeared)
    await store.finish()
    #expect(checks.value == 2)
  }

  @Test func offersTheTrashWhenTheCommandIsNotInstalled() async throws {
    let store = await store(usual) { $0.cleaner.canRun = { _ in false } }
    let item = try #require(store.state.items.first { $0.path == brew })
    #expect(item.command == nil)
    #expect(item.methods == [.trash, .deletePermanently])
    #expect(store.state.method(of: item) == .trash)
  }

  @Test func offersTheCommandWhenItIsInstalled() async throws {
    let store = await store(usual)
    let item = try #require(store.state.items.first { $0.path == brew })
    #expect(item.command?.line == "brew cleanup")
    #expect(store.state.method(of: item) == .officialCommand)
  }

  /// The Trash would take the person's data with it, so there is nothing to offer.
  @Test func neverOffersToRemoveUserDataWhenItsCommandIsMissing() async {
    let docker = (path: ["Docker"], bytes: Int64(40))
    let installed = await store([docker])
    #expect(installed.state.items.map(\.methods) == [[.officialCommand]])

    let missing = await store([docker]) { $0.cleaner.canRun = { _ in false } }
    #expect(missing.state.items.isEmpty)
  }

  /// The App Store edition: the tool is there, but the app may not run it.
  private func sandboxed(_ values: inout DependencyValues) {
    values.cleaner.canRun = { _ in false }
    values.cleaner.isInstalled = { _ in true }
  }

  @Test func offersTheTrashAndTheCommandToCopyWhenItCannotRunIt() async throws {
    let copied = LockIsolated<[String]>([])
    let store = await store(usual) {
      sandboxed(&$0)
      $0.fileActions.copyText = { text in copied.withValue { $0.append(text) } }
    }
    let item = try #require(store.state.items.first { $0.path == brew })
    #expect(item.methods == [.trash, .deletePermanently])
    #expect(item.commandToCopy == "brew cleanup")

    await store.send(.copyCommandTapped("brew cleanup"))
    await store.finish()
    #expect(copied.value == ["brew cleanup"])
  }

  @Test func showsNoCommandWhenTheToolIsNotInstalled() async throws {
    let store = await store(usual) { $0.cleaner.canRun = { _ in false } }
    let item = try #require(store.state.items.first { $0.path == brew })
    #expect(item.commandToCopy == nil)
  }

  @Test func neverCleansWhatOnlyItsOwnCommandMay() async {
    // `clean` is left unimplemented: calling it would fail the test.
    let store = await store([(path: ["Docker"], bytes: 40)]) { sandboxed(&$0) }
    #expect(store.state.items.isEmpty)
    #expect(store.state.commandOnly.map(\.commandToCopy) == ["docker system prune"])
    #expect(store.state.selected.isEmpty)

    await store.send(.reviewTapped)
    #expect(store.state.review == nil)
  }

  @Test func theGroupCheckboxSelectsAndClearsItsItems() async throws {
    let store = await store(usual)
    let xcode = try #require(store.state.groups.first { $0.items.count == 2 })

    await store.send(.groupToggled(xcode.id, true))
    #expect(store.state.selected.map(\.id) == [derived, archives, brew])
    await store.send(.groupToggled(xcode.id, false))
    #expect(store.state.selected.map(\.id) == [brew])
  }
}

extension SweepFeatureTests {
  /// A store that has already looked through a scan with the given folders.
  @Test func keepingAFolderTakesItOffTheListAndUndoPutsItBack() async {
    let kept = LockIsolated<[URL]>([])
    let store = await store(usual) {
      $0.keptFolders.load = { kept.value }
      $0.keptFolders.keep = { url in kept.withValue { $0.append(url) } }
      $0.keptFolders.stopKeeping = { url in kept.withValue { $0.removeAll { $0 == url } } }
    }
    store.exhaustivity = .off
    let before = store.state.items.count

    await store.send(.keepTapped(derived))
    #expect(kept.value.map(\.lastPathComponent) == ["DerivedData"])
    #expect(store.state.items.count == before - 1)
    #expect(!store.state.items.contains { $0.path == derived })
    #expect(store.state.justKept?.path == derived)

    await store.send(.undoKeepTapped)
    #expect(kept.value.isEmpty)
    #expect(store.state.items.count == before)
    #expect(store.state.justKept == nil)
    await store.finish()
  }

  private func store(
    _ folders: [(path: [String], bytes: Int64)],
    configure: @escaping (inout DependencyValues) -> Void = { _ in }
  ) async -> TestStoreOf<SweepFeature> {
    let dependencies: (inout DependencyValues) -> Void = {
      $0.date = .constant(now)
      $0.volume.freeBytes = { _ in 1_000 }
      $0.rules.verdict = { Self.verdict($0) }
      $0.scanHistory.snapshots = { [] }
      $0.nodeProjects.inspect = { _ in nil }
      $0.cleaner.appCheck = { { _ in nil } }
      $0.cleaner.canRun = { _ in true }
      $0.cleaner.isInstalled = { _ in false }
      $0.scanIndex.find = { visit in
        folders.compactMap { folder in
          [.take, .takeAndDescend].contains(visit(folder.path))
            ? FoundFolder(path: folder.path, totalBytes: folder.bytes, lastModified: nil, lastAccessed: nil)
            : nil
        }
      }
      configure(&$0)
    }
    // The app searches the scan; the screen is then tested with what it got.
    var state = AppFeature.State()
    state.lastScan = scan
    let app = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      dependencies(&$0)
      $0.scanHistory.setSweepable = { _, _ in }
    }
    app.exhaustivity = .off
    await app.send(.sweep(.scanChanged))
    await app.finish()
    await app.skipReceivedActions()

    let store = TestStore(initialState: app.state.sweep) {
      SweepFeature()
    } withDependencies: {
      dependencies(&$0)
    }
    store.exhaustivity = .off
    return store
  }
}
