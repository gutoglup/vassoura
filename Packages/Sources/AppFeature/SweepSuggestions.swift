import ComposableArchitecture
import Foundation
import RulesKit

/// Finding what to suggest, and how the suggestions are grouped.
extension SweepFeature {
  /// What the rules know, then each project that owns a `node_modules`.
  func search(_ root: URL) -> Effect<Action> {
    .run { [scanIndex, rules, nodeProjects, cleaner, date] send in
      let found = try await scanIndex.find { path in
        let verdict = rules.verdict(Self.url(of: path, in: root))
        if verdict.status == .protected { return .skip }
        return verdict.ruleID != nil || path.last == "node_modules" ? .take : .descend
      }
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
      await send(.found(known))
      await send(.commandOnlyFound(commandOnly))
      for var item in packages.sorted(by: Self.larger) {
        try Task.checkCancellation()
        guard let project = await nodeProjects.inspect(item.url) else { continue }
        item.project = project
        item.verdict = project.verdict(now: date.now)
        // A project that was active or has uncommitted changes is never suggested.
        if item.verdict.status == .canSweep { await send(.projectFound(item)) }
      }
      await send(.searchFinished)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      await send(.found([]))
      await send(.searchFinished)
    }
    .cancellable(id: CancelID.search, cancelInFlight: true)
  }

  func loadFreeSpace(_ root: URL) -> Effect<Action> {
    .run { [volume] send in await send(.freeSpaceLoaded(volume.freeBytes(root))) }
  }

  func checkBlocked(_ items: [Item]) -> Effect<Action> {
    guard !items.isEmpty else { return .none }
    return .run { [cleaner] send in
      var blocked: [Path: String] = [:]
      for item in items {
        blocked[item.path] = await cleaner.blockingApp(item.url)
      }
      await send(.blockedChecked(checked: items.map(\.path), blocked: blocked))
    }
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
      case "xcode": String(localized: .suggestionsGroupBuildOutput)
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
