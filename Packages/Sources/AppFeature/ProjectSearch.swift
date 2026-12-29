import CleanKit
import ComposableArchitecture
import Foundation
import LogKit
import RulesKit
import ScanKit

/// One search of the stored scan for the Folders and Sweep screens: the index is
/// loaded once, and each project is read once.
extension AppFeature {
  /// Starts the search, unless this scan was already searched.
  func searchIfDue(_ state: inout State) -> Effect<Action> {
    guard let scan = state.lastScan, scan.updatedAt != state.sweep.searchedScan else { return .none }
    state.sweep.searchedScan = scan.updatedAt
    state.sweep.isSearching = true
    state.folders.forgetProjects()
    return ProjectSearch(root: scan.root).run()
      .cancellable(id: CancelID.search, cancelInFlight: true)
  }
}

/// The folders one screen takes from the search, parents first, so what is inside
/// a taken folder is left out.
private struct Outermost {
  private(set) var folders: [FoundFolder] = []
  private var paths: Set<[String]> = []

  mutating func add(_ folder: FoundFolder) {
    let isInside = (1..<max(folder.path.count, 1)).contains { paths.contains(Array(folder.path.prefix($0))) }
    guard !isInside else { return }
    paths.insert(folder.path)
    folders.append(folder)
  }
}

/// What Sweep makes of the folders it took.
private struct SweepFindings {
  /// What a rule suggests as it is.
  var known: [SweepFeature.Item] = []
  /// What only a command to copy can free.
  var commandOnly: [SweepFeature.Item] = []
  /// What no rule speaks for: its project says whether it can be swept.
  var unjudged: [[String]: SweepFeature.Item] = [:]
}

private struct ProjectSearch: Sendable {
  let root: URL
  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.rules) var rules
  @Dependency(\.nodeProjects) var nodeProjects
  @Dependency(\.buildFolders) var buildFolders
  @Dependency(\.cleaner) var cleaner
  @Dependency(\.date) var date

  /// What the rules know, then each project that owns a `node_modules` or a build folder.
  func run() -> Effect<AppFeature.Action> {
    .run { send in
      try await search(send)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The search for what can be swept failed", error)
      await send(.folders(.sweepableFound([])))
      await send(.folders(.projectsInspected))
      await send(.sweep(.found([])))
      await send(.sweep(.searchFinished))
    }
  }

  private func search(_ send: Send<AppFeature.Action>) async throws {
    let (folders, sweep) = try await find()
    // What no rule speaks for was taken to look at its project.
    let unjudged = folders.filter { rules.verdict(url(of: $0)).status == .review }
    let ofFolders = Set(unjudged.map(\.path))
    let findings = judge(sweep)

    await send(.folders(.sweepableFound(folders.filter { !ofFolders.contains($0.path) })))
    // One check for the whole list. Each answer goes before its items, so none
    // is offered as free while the check is still to come.
    let blockingApp = cleaner.appCheck()
    await send(.sweep(SweepFeature.checked(findings.known, with: blockingApp)))
    await send(.sweep(.found(findings.known)))
    await send(.sweep(.commandOnlyFound(findings.commandOnly)))

    var projects = Dictionary(uniqueKeysWithValues: unjudged.map { ($0.path, $0) })
    for folder in sweep where findings.unjudged[folder.path] != nil {
      projects[folder.path] = folder
    }
    // Largest first, one at a time, so results arrive where they matter.
    let ordered = projects.values.sorted {
      ($0.totalBytes, $1.path.joined(separator: "/")) > ($1.totalBytes, $0.path.joined(separator: "/"))
    }
    for folder in ordered {
      try Task.checkCancellation()
      let item = await inspect(folder, for: findings.unjudged[folder.path], inFolders: ofFolders, send)
      // A project that was active or has uncommitted changes is never suggested.
      guard let item, item.verdict.status == .canSweep else { continue }
      await send(.sweep(SweepFeature.checked([item], with: blockingApp)))
      await send(.sweep(.projectFound(item)))
    }
    await send(.folders(.projectsInspected))
    await send(.sweep(.searchFinished))
  }

  /// Loads the index once. Each screen keeps the outermost folders it takes.
  private func find() async throws -> (folders: [FoundFolder], sweep: [FoundFolder]) {
    let found = try await scanIndex.find { path in
      let folder = SweepFeature.url(of: path, in: root)
      let verdict = rules.verdict(folder)
      // Nothing inside a protected folder is ever offered.
      if verdict.status == .protected { return .skip }
      let takes = Takes(path, at: folder, verdict, buildFolders)
      if takes.folders, takes.sweep { return .take }
      // One screen still looks for what is inside.
      return takes.folders || takes.sweep ? .takeAndDescend : .descend
    }

    var folders = Outermost()
    var sweep = Outermost()
    for folder in found.sorted(by: { $0.path.count < $1.path.count }) {
      let url = url(of: folder)
      let takes = Takes(folder.path, at: url, rules.verdict(url), buildFolders)
      if takes.folders { folders.add(folder) }
      if takes.sweep { sweep.add(folder) }
    }
    return (folders.folders, sweep.folders)
  }

  private func judge(_ folders: [FoundFolder]) -> SweepFindings {
    var findings = SweepFindings()
    for folder in folders where folder.totalBytes > 0 {
      let url = url(of: folder)
      let verdict = rules.verdict(url)
      var item = SweepFeature.Item(path: folder.path, url: url, sizeInBytes: folder.totalBytes, verdict: verdict)
      if let command = item.command, !cleaner.canRun(command) {
        item.isCommandMissing = true
        item.commandToCopy = cleaner.isInstalled(command) ? command.lineToType : nil
      }
      if verdict.ruleID == nil {
        findings.unjudged[folder.path] = item
      } else if !verdict.isUserData || item.command != nil {
        findings.known.append(item)
      } else if item.commandToCopy != nil {
        findings.commandOnly.append(item)
      }
    }
    return findings
  }

  /// Reads the project once, tells Folders if it asked, and returns Sweep's item
  /// with what was read.
  private func inspect(
    _ folder: FoundFolder,
    for item: SweepFeature.Item?,
    inFolders: Set<[String]>,
    _ send: Send<AppFeature.Action>
  ) async -> SweepFeature.Item? {
    let url = url(of: folder)
    var item = item
    if folder.path.last == "node_modules", let project = await nodeProjects.inspect(url) {
      if inFolders.contains(folder.path) { await send(.folders(.projectInspected(folder, project))) }
      item?.project = project
      item?.verdict = project.verdict(now: date.now)
    } else if let build = await buildFolders.inspect(url) {
      if inFolders.contains(folder.path) { await send(.folders(.buildInspected(folder, build))) }
      item?.buildProject = build
      item?.verdict = build.verdict(now: date.now)
    } else {
      return nil
    }
    return item
  }

  private func url(of folder: FoundFolder) -> URL {
    SweepFeature.url(of: folder.path, in: root)
  }
}

/// Which screens take a folder that isn't protected as a whole.
private struct Takes {
  /// What can be swept, and what may belong to a project.
  let folders: Bool
  /// What a rule knows, or a project may own.
  let sweep: Bool

  init(_ path: [String], at url: URL, _ verdict: FolderVerdict, _ buildFolders: BuildFolderClient) {
    let isPackages = path.last == "node_modules"
    let isRuleless = verdict.ruleID == nil && (isPackages || buildFolders.recognize(url) != nil)
    folders = verdict.status == .canSweep || isRuleless
    sweep = verdict.ruleID != nil || isRuleless
  }
}
