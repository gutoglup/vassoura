import CleanKit
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit

/// What the Sweep screen keeps up to date, and how the suggestions are grouped.
extension SweepFeature {
  func loadFreeSpace(_ root: URL) -> Effect<Action> {
    .run { [volume] send in await send(.freeSpaceLoaded(volume.freeBytes(root))) }
  }

  func checkBlocked(_ items: [Item]) -> Effect<Action> {
    guard !items.isEmpty else { return .none }
    return .run { [cleaner] send in
      await send(Self.checked(items, with: cleaner.appCheck()))
    }
  }

  static func checked(_ items: [Item], with blockingApp: (URL) -> String?) -> Action {
    var blocked: [Path: String] = [:]
    for item in items {
      blocked[item.path] = blockingApp(item.url)
    }
    return .blockedChecked(checked: items.map(\.path), blocked: blocked)
  }

  static func url(of path: Path, in root: URL) -> URL {
    path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
  }

  /// Without the folders the person keeps, and without anything inside or
  /// around one. An unreadable list shows everything: the cleaner refuses.
  func visible(_ items: [Item]) -> [Item] {
    guard let kept = try? keptFolders.load() else { return items }
    return items.filter { KeptFolders.overlaps($0.url, kept) == nil }
  }

  /// Zero while the list can't be read: the count is only for the line on the screen.
  func keptTotal() -> Int {
    (try? keptFolders.load())?.count ?? 0
  }

  static func larger(_ first: Item, _ second: Item) -> Bool {
    (first.sizeInBytes, second.url.path) > (second.sizeInBytes, first.url.path)
  }

  struct GroupName: Hashable {
    let title: String
    let subtitle: String
  }

  /// Local AI models. Each one can be downloaded again, but they are large, so they get a group of their own.
  static let modelRules: Set<String> = ["ollama.models", "huggingface.hub", "lmstudio.models"]

  /// Rules whose group does not depend on the owner.
  private static func fixedGroup(ruleID: String) -> GroupName? {
    if modelRules.contains(ruleID) {
      return GroupName(
        title: String(localized: .suggestionsGroupAiModels),
        subtitle: String(localized: .suggestionsGroupDownloadedModels)
      )
    }
    if packageCaches.contains(ruleID) {
      return GroupName(
        title: String(localized: .suggestionsGroupPackageManagers),
        subtitle: String(localized: .suggestionsGroupDownloadedPackages)
      )
    }
    return nil
  }

  static func groupName(_ item: Item) -> GroupName {
    let owner = item.verdict.owner ?? "Node.js"
    let ruleID = item.verdict.ruleID ?? ""
    if item.project != nil {
      return GroupName(title: owner, subtitle: String(localized: .suggestionsGroupOldNodeModules))
    }
    if let fixed = fixedGroup(ruleID: ruleID) {
      return fixed
    }
    let subtitle =
      switch ruleID.split(separator: ".").first {
      case "xcode", "swiftpm": String(localized: .suggestionsGroupBuildOutput)
      case "simulators": String(localized: .suggestionsGroupDevicesAndCaches)
      case "runner": String(localized: .suggestionsGroupJobFiles)
      case "gradle": String(localized: .suggestionsGroupDependencies)
      case "vscode": String(localized: .suggestionsGroupDownloadedPackages)
      case "docker": String(localized: .suggestionsGroupImagesAndContainers)
      case "android": String(localized: .suggestionsGroupVirtualDevices)
      default: String(localized: .suggestionsGroupToolchains)
      }
    return GroupName(title: owner, subtitle: subtitle)
  }
}
