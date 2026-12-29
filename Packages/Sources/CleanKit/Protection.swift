import Foundation
import RulesKit

/// The folders that are never removed, whatever the screen or the rules say.
struct Protection: Sendable {
  private let home: [String]
  let homeFolder: URL
  /// The home folder as it was given, which may itself go through a link.
  private let homeAsGiven: [String]
  /// Nothing inside these, and nothing that contains one of them.
  private let protected: [[String]]
  /// The same, for folders the rules mark as the person's data.
  private let userData: [[String]]
  /// Too broad to remove as a whole; folders inside them may be.
  private let structural: [[String]]

  private static let fixed = [
    "Documents", "Desktop", "Pictures", "Movies", "Music", ".ssh", ".gnupg", ".vassoura",
    "Library/Mail", "Library/Messages", "Library/Keychains", "Library/Mobile Documents",
    "Library/CloudStorage", "Library/Photos", "Library/Application Support/Vassoura",
    // The app's own data in the sandboxed edition, history included.
    "Library/Containers/io.github.gutoglup.Vassoura",
  ]

  private static let whole = [
    "Library", "Library/Application Support", "Library/Containers", "Library/Group Containers",
    "Library/Preferences", "Library/Developer",
  ]

  init(home: URL, userDataFolders: [URL]) {
    let homeFolder = Self.resolved(home)
    self.homeFolder = homeFolder
    self.home = Self.components(homeFolder)
    homeAsGiven = Self.components(home)
    // A protected folder may be a link: guard the name and where it leads.
    let both = { (url: URL) in [Self.components(url), Self.components(Self.resolved(url))] }
    protected = Self.fixed.flatMap { both(homeFolder.appending(path: $0)) }
    structural = Self.whole.flatMap { both(homeFolder.appending(path: $0)) }
    userData = userDataFolders.flatMap(both)
  }

  /// Checks the path as given and the place it really leads to.
  func check(_ folder: URL) throws(CleanRefusal) {
    var info = stat()
    guard lstat(folder.path(percentEncoded: false).withoutTrailingSlash, &info) == 0 else { throw .missing }
    guard info.st_mode & S_IFMT != S_IFLNK else { throw .symbolicLink }

    for path in [Self.components(folder.standardizedFileURL), Self.components(Self.resolved(folder))] {
      if protected.contains(where: { Self.overlaps(path, $0) }) || structural.contains(path) { throw .protected }
      if userData.contains(where: { Self.overlaps(path, $0) }) { throw .userData }
    }
    let real = Self.components(Self.resolved(folder))
    guard real.count > home.count, real.starts(with: home) else { throw .outsideHome }
    // The rules judge the path as written. Through a link or a "..", a folder
    // would borrow the verdict of a place it isn't in.
    let below = real.dropFirst(home.count)
    let written = Self.components(folder)
    guard written == home + below || written == homeAsGiven + below else { throw .symbolicLink }
  }

  /// Whether a protected folder, or one of the person's data, is somewhere inside.
  func holdsProtected(_ folder: URL) -> Bool {
    let paths = [Self.components(folder.standardizedFileURL), Self.components(Self.resolved(folder))]
    return (protected + userData).contains { guarded in
      paths.contains { guarded.count > $0.count && guarded.starts(with: $0) }
    }
  }

  /// Whether this is the home folder, or contains it.
  func isWholeHome(_ folder: URL) -> Bool {
    let paths = [Self.components(folder.standardizedFileURL), Self.components(Self.resolved(folder))]
    return paths.contains { home.starts(with: $0) || homeAsGiven.starts(with: $0) }
  }

  /// Whether the folder really is in the Trash of the home folder.
  func isInTrash(_ folder: URL) -> Bool {
    Self.components(Self.resolved(folder)).starts(with: home + [".trash"])
  }

  /// Whether the folder really is below `container`, and is not `container` itself.
  static func isStrictlyInside(_ folder: URL, _ container: URL) -> Bool {
    let inner = components(resolved(folder))
    let outer = components(resolved(container))
    return inner.count > outer.count && inner.starts(with: outer)
  }

  /// Whether a folder between this one and the home folder is a git repository.
  /// The home folder itself doesn't count: some people keep their settings there.
  func isInsideRepository(_ folder: URL) -> Bool {
    var parent = Self.resolved(folder).deletingLastPathComponent()
    while Self.components(parent).count > home.count {
      let git = parent.appending(path: ".git").path(percentEncoded: false)
      if FileManager.default.fileExists(atPath: git) { return true }
      parent.deleteLastPathComponent()
    }
    return false
  }

  /// One is inside the other, or they are the same folder.
  private static func overlaps(_ first: [String], _ second: [String]) -> Bool {
    first.starts(with: second) || second.starts(with: first)
  }

  /// Lowercased: the default file system ignores case.
  private static func components(_ url: URL) -> [String] {
    url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
  }

  /// The path with every link followed.
  private static func resolved(_ url: URL) -> URL {
    let path = url.path(percentEncoded: false).withoutTrailingSlash
    guard let real = realpath(path, nil) else { return url.standardizedFileURL }
    defer { free(real) }
    return URL(filePath: String(cString: real))
  }
}

extension String {
  var withoutTrailingSlash: String {
    count > 1 && hasSuffix("/") ? String(dropLast()) : self
  }
}
