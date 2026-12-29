import ComposableArchitecture
import Foundation
import LogKit
import RulesKit
import ScanKit

/// Finding what to suggest, and how the suggestions are grouped.
extension SweepFeature {
  /// What the rules know, then each project that owns a `node_modules` or a build folder.
  func search(_ root: URL) -> Effect<Action> {
    .run { [scanIndex, rules, nodeProjects, buildFolders, cleaner, date] send in
      let found = try await scanIndex.find { Self.visit($0, in: root, rules, buildFolders) }
      var known: [Item] = []
      var packages: [Item] = []
      var commandOnly: [Item] = []
      for folder in found where folder.totalBytes > 0 {
        let url = Self.url(of: folder.path, in: root)
        let verdict = rules.verdict(url)
        var item = Item(path: folder.path, url: url, sizeInBytes: folder.totalBytes, verdict: verdict)
        if let command = item.command, !cleaner.canRun(command) {
          item.isCommandMissing = true
          item.commandToCopy = cleaner.isInstalled(command) ? command.lineToType : nil
        }
        if verdict.ruleID == nil {
          packages.append(item)
        } else if !verdict.isUserData || item.command != nil {
          known.append(item)
        } else if item.commandToCopy != nil {
          commandOnly.append(item)
        }
      }
      // One check for the whole list. Each answer goes before its items, so none
      // is offered as free while the check is still to come.
      let blockingApp = cleaner.appCheck()
      await send(Self.checked(known, with: blockingApp))
      await send(.found(known))
      await send(.commandOnlyFound(commandOnly))
      for item in packages.sorted(by: Self.larger) {
        try Task.checkCancellation()
        guard let judged = await Self.judged(item, nodeProjects, buildFolders, now: date.now) else { continue }
        // A project that was active or has uncommitted changes is never suggested.
        guard judged.verdict.status == .canSweep else { continue }
        await send(Self.checked([judged], with: blockingApp))
        await send(.projectFound(judged))
      }
      await send(.searchFinished)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The search for suggestions failed", error)
      await send(.found([]))
      await send(.searchFinished)
    }
    .cancellable(id: CancelID.search, cancelInFlight: true)
  }

  /// What a rule knows, or a project may own, is taken as a whole.
  private static func visit(
    _ path: Path, in root: URL, _ rules: RulesClient, _ buildFolders: BuildFolderClient
  ) -> FolderVisit {
    let folder = url(of: path, in: root)
    let verdict = rules.verdict(folder)
    if verdict.status == .protected { return .skip }
    if verdict.ruleID != nil || path.last == "node_modules" { return .take }
    return buildFolders.recognize(folder) != nil ? .take : .descend
  }

  /// The item with the verdict of the project it belongs to, or `nil` when it
  /// turns out to belong to none.
  private static func judged(
    _ item: Item, _ nodeProjects: NodeProjectClient, _ buildFolders: BuildFolderClient, now: Date
  ) async -> Item? {
    var item = item
    if item.path.last == "node_modules", let project = await nodeProjects.inspect(item.url) {
      item.project = project
      item.verdict = project.verdict(now: now)
    } else if let build = await buildFolders.inspect(item.url) {
      item.buildProject = build
      item.verdict = build.verdict(now: now)
    } else {
      return nil
    }
    return item
  }

  func loadFreeSpace(_ root: URL) -> Effect<Action> {
    .run { [volume] send in await send(.freeSpaceLoaded(volume.freeBytes(root))) }
  }

  func checkBlocked(_ items: [Item]) -> Effect<Action> {
    guard !items.isEmpty else { return .none }
    return .run { [cleaner] send in
      await send(Self.checked(items, with: cleaner.appCheck()))
    }
  }

  private static func checked(_ items: [Item], with blockingApp: (URL) -> String?) -> Action {
    var blocked: [Path: String] = [:]
    for item in items {
      blocked[item.path] = blockingApp(item.url)
    }
    return .blockedChecked(checked: items.map(\.path), blocked: blocked)
  }

  private static func url(of path: Path, in root: URL) -> URL {
    path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
  }

  static func larger(_ first: Item, _ second: Item) -> Bool {
    (first.sizeInBytes, second.url.path) > (second.sizeInBytes, first.url.path)
  }

  struct GroupName: Hashable {
    let title: String
    let subtitle: String
  }

  static func groupName(_ item: Item) -> GroupName {
    let owner = item.verdict.owner ?? "Node.js"
    let ruleID = item.verdict.ruleID ?? ""
    if item.project != nil {
      return GroupName(title: owner, subtitle: String(localized: .suggestionsGroupOldNodeModules))
    }
    if packageCaches.contains(ruleID) {
      return GroupName(
        title: String(localized: .suggestionsGroupPackageManagers),
        subtitle: String(localized: .suggestionsGroupDownloadedPackages)
      )
    }
    let subtitle =
      switch ruleID.split(separator: ".").first {
      case "xcode", "swiftpm": String(localized: .suggestionsGroupBuildOutput)
      case "simulators": String(localized: .suggestionsGroupDevicesAndCaches)
      case "runner": String(localized: .suggestionsGroupJobFiles)
      case "gradle": String(localized: .suggestionsGroupDependencies)
      case "docker": String(localized: .suggestionsGroupImagesAndContainers)
      case "android": String(localized: .suggestionsGroupVirtualDevices)
      default: String(localized: .suggestionsGroupToolchains)
      }
    return GroupName(title: owner, subtitle: subtitle)
  }
}
