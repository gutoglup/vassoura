import AppKit
import Dependencies
import DependenciesMacros
import Foundation
import LogKit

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
  /// Opens every granted folder, until the app quits, and returns them. The
  /// sandbox denies reading them before this.
  public var open: @Sendable () -> [URL] = { [] }
}

/// The parts that touch the system are passed in.
struct FolderAccessStore: Sendable {
  var home: URL
  var load: @Sendable (_ key: String) -> Data?
  var save: @Sendable (_ data: Data?, _ key: String) -> Void
  var bookmark: @Sendable (URL) throws -> Data
  /// `nil` when the bookmark no longer leads anywhere. A stale one still works,
  /// but has to be written again.
  var resolve: @Sendable (Data) -> (url: URL, isStale: Bool)?
  var exists: @Sendable (URL) -> Bool
  /// The open panel, starting at the folder that is asked for.
  var pick: @Sendable (URL) async -> URL?
  /// Starts using the access a resolved bookmark carries.
  var start: @Sendable (URL) -> Void = { _ in }

  private static func key(_ kind: AccessFolder.Kind) -> String { "folderAccess.\(kind.rawValue)" }

  private static func path(_ url: URL) -> [String] {
    url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
  }

  func folders() -> [AccessFolder] {
    AccessFolder.Kind.allCases.map { kind in
      let url = kind.url(home: home)
      let saved = load(Self.key(kind))
      let granted = saved.map { leads($0, to: url, key: Self.key(kind)) } ?? false
      // Without access the sandbox can't tell whether it exists, so assume it does.
      return AccessFolder(
        kind: kind, url: url, isPresent: granted || exists(url), isGranted: granted,
        isLost: saved != nil && !granted
      )
    }
  }

  /// Whether the saved access still opens `folder`, renewing it if it is stale.
  /// A folder that moved is no longer the one that was asked for.
  private func leads(_ saved: Data, to folder: URL, key: String) -> Bool {
    guard let found = resolve(saved), Self.path(found.url) == Self.path(folder) else { return false }
    // If it can't be written again, the old one is kept and tried next time.
    if found.isStale {
      do {
        save(try bookmark(found.url), key)
      } catch {
        ModuleLog.folderAccess.failure("Saved access to a folder couldn't be renewed", error)
      }
    }
    return true
  }

  func open() -> [URL] {
    folders().filter(\.isGranted).compactMap { folder in
      guard let found = load(Self.key(folder.kind)).flatMap(resolve) else { return nil }
      start(found.url)
      return folder.url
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
    let started = LockIsolated<Set<String>>([])
    return Self(
      home: realHome,
      load: { UserDefaults.standard.data(forKey: $0) },
      save: { UserDefaults.standard.set($0, forKey: $1) },
      bookmark: { url in
        // Writing a bookmark for a saved folder again needs the access open.
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData(options: .withSecurityScope)
      },
      resolve: { data in
        var isStale = false
        do {
          let url = try URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
          return (url, isStale)
        } catch {
          ModuleLog.folderAccess.failure("Saved access to a folder couldn't be opened", error)
          return nil
        }
      },
      exists: { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
      pick: { folder in
        await MainActor.run {
          let panel = NSOpenPanel()
          panel.canChooseDirectories = true
          panel.canChooseFiles = false
          panel.showsHiddenFiles = true
          panel.directoryURL = folder
          panel.message = String(localized: .folderAccessPanelMessage)
          panel.prompt = String(localized: .folderAccessPanelAllowButton)
          return panel.runModal() == .OK ? panel.url : nil
        }
      },
      start: { url in
        started.withValue { open in
          let path = url.path(percentEncoded: false)
          if !open.contains(path), url.startAccessingSecurityScopedResource() { open.insert(path) }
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
      revoke: { store.revoke($0) },
      open: { store.open() }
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
