import Foundation

/// A folder the person can give the sandboxed app access to.
public struct AccessFolder: Equatable, Identifiable, Sendable {
  public enum Kind: String, CaseIterable, Sendable {
    /// Covers every other one inside the home folder.
    case home
    case developer, caches, npm, pnpm, gradle, android
    /// Outside the home folder, so the home folder doesn't cover it.
    case simulatorRuntimes

    public var title: String {
      switch self {
      case .home: String(localized: "Home folder")
      case .developer: String(localized: "Xcode and simulators")
      case .caches: String(localized: "App and package caches")
      case .npm: String(localized: "npm downloads")
      case .pnpm: String(localized: "pnpm store")
      case .gradle: String(localized: "Gradle")
      case .android: String(localized: "Android virtual devices")
      case .simulatorRuntimes: String(localized: "Simulator runtimes")
      }
    }

    public var reason: String {
      switch self {
      case .home: String(localized: "Shows everything that takes up space and covers all the items below.")
      case .developer: String(localized: "Build output, device symbols, archives and simulator data.")
      case .caches: String(localized: "Homebrew, CocoaPods and Yarn downloads, among others.")
      case .npm: String(localized: "Packages npm downloads again when needed.")
      case .pnpm: String(localized: "Packages shared between your projects.")
      case .gradle: String(localized: "Downloaded dependencies and Gradle versions.")
      case .android: String(localized: "Emulators and the data inside them.")
      case .simulatorRuntimes: String(localized: "Installed iOS, watchOS and tvOS versions.")
      }
    }

    public func url(home: URL) -> URL {
      let path: String
      switch self {
      case .home: return home
      case .developer: path = "Library/Developer"
      case .caches: path = "Library/Caches"
      case .npm: path = ".npm"
      case .pnpm: path = "Library/pnpm"
      case .gradle: path = ".gradle"
      case .android: path = ".android"
      case .simulatorRuntimes: return URL(filePath: "/Library/Developer/CoreSimulator", directoryHint: .isDirectory)
      }
      return home.appending(path: path, directoryHint: .isDirectory)
    }
  }

  public var kind: Kind
  public var url: URL
  /// The folder exists on this Mac.
  public var isPresent: Bool
  public var isGranted: Bool

  /// Access was given once and no longer leads to the folder: it was moved,
  /// deleted or replaced, or the saved access can't be read.
  public var isLost: Bool

  public var id: Kind { kind }

  /// The path as the person writes it. The sandbox's own `~` is the container,
  /// so the real home folder is used.
  public var shortPath: String {
    var path = url.path(percentEncoded: false)
    var home = FolderAccessStore.realHome.path(percentEncoded: false)
    if path.count > 1, path.hasSuffix("/") { path.removeLast() }
    if home.hasSuffix("/") { home.removeLast() }
    if path == home { return "~" }
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }

  public init(kind: Kind, url: URL, isPresent: Bool = true, isGranted: Bool = false, isLost: Bool = false) {
    self.kind = kind
    self.url = url
    self.isPresent = isPresent
    self.isGranted = isGranted
    self.isLost = isLost
  }
}
