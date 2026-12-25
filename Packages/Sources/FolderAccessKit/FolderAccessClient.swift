import AppKit
import Dependencies
import DependenciesMacros
import Foundation

public enum ChooseResult: Equatable, Sendable {
  case granted
  case cancelled
  /// Another folder was picked. Nothing was kept.
  case wrongFolder
}

/// Access to folders the person picks, kept as security-scoped bookmarks.
@DependencyClient
public struct FolderAccessClient: Sendable {
  public var isSandboxed: @Sendable () -> Bool = { false }
  public var folders: @Sendable () -> [AccessFolder] = { [] }
  public var choose: @Sendable (_ kind: AccessFolder.Kind) async throws -> ChooseResult
  public var revoke: @Sendable (_ kind: AccessFolder.Kind) -> Void
}

/// The parts that touch the system are passed in.
struct FolderAccessStore: Sendable {
  var home: URL
  var load: @Sendable (_ key: String) -> Data?
  var save: @Sendable (_ data: Data?, _ key: String) -> Void
  var bookmark: @Sendable (URL) throws -> Data
  /// `nil` when the bookmark no longer leads anywhere.
  var resolve: @Sendable (Data) -> URL?
  var exists: @Sendable (URL) -> Bool
  /// The open panel, starting at the folder that is asked for.
  var pick: @Sendable (URL) async -> URL?

  private static func key(_ kind: AccessFolder.Kind) -> String { "folderAccess.\(kind.rawValue)" }

  private static func path(_ url: URL) -> [String] {
    url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
  }

  func folders() -> [AccessFolder] {
    AccessFolder.Kind.allCases.map { kind in
      let url = kind.url(home: home)
      // A folder that moved is no longer the one that was asked for.
      let granted = load(Self.key(kind)).flatMap(resolve).map { Self.path($0) == Self.path(url) } ?? false
      // Without access the sandbox can't tell whether it exists, so assume it does.
      return AccessFolder(kind: kind, url: url, isPresent: granted || exists(url), isGranted: granted)
    }
  }

  func choose(_ kind: AccessFolder.Kind) async throws -> ChooseResult {
    let wanted = kind.url(home: home)
    guard let picked = await pick(wanted) else { return .cancelled }
    guard Self.path(picked) == Self.path(wanted) else { return .wrongFolder }
    save(try bookmark(picked), Self.key(kind))
    return .granted
  }

  func revoke(_ kind: AccessFolder.Kind) {
    save(nil, Self.key(kind))
  }
}

extension FolderAccessStore {
  /// The real home folder: inside the sandbox the usual calls return the container.
  static var realHome: URL {
    guard let entry = getpwuid(getuid()) else { return FileManager.default.homeDirectoryForCurrentUser }
    return URL(filePath: String(cString: entry.pointee.pw_dir), directoryHint: .isDirectory)
  }

  static var live: Self {
    Self(
      home: realHome,
      load: { UserDefaults.standard.data(forKey: $0) },
      save: { UserDefaults.standard.set($0, forKey: $1) },
      bookmark: { try $0.bookmarkData(options: .withSecurityScope) },
      resolve: { data in
        var isStale = false
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
      },
      exists: { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
      pick: { folder in
        await MainActor.run {
          let panel = NSOpenPanel()
          panel.canChooseDirectories = true
          panel.canChooseFiles = false
          panel.showsHiddenFiles = true
          panel.directoryURL = folder
          panel.message = String(localized: "Choose the folder shown, then allow access.")
          panel.prompt = String(localized: "Allow")
          return panel.runModal() == .OK ? panel.url : nil
        }
      }
    )
  }
}

extension FolderAccessClient: DependencyKey {
  public static var liveValue: Self {
    let store = FolderAccessStore.live
    return Self(
      isSandboxed: { ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil },
      folders: { store.folders() },
      choose: { try await store.choose($0) },
      revoke: { store.revoke($0) }
    )
  }

  public static var testValue: Self {
    var client = Self()
    client.isSandboxed = { false }
    return client
  }
}

extension DependencyValues {
  public var folderAccess: FolderAccessClient {
    get { self[FolderAccessClient.self] }
    set { self[FolderAccessClient.self] = newValue }
  }
}
