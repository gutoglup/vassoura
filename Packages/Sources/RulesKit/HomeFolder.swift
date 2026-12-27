import Foundation

/// The person's own home folder. In the App Sandbox the usual calls answer with
/// the app's container, where none of the person's folders are: rules and
/// protection built on it would not match them.
public enum HomeFolder {
  public static var real: URL {
    resolve(
      isSandboxed: ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil,
      account: accountHome,
      process: FileManager.default.homeDirectoryForCurrentUser
    )
  }

  /// Outside the sandbox the process decides, as it always did.
  static func resolve(isSandboxed: Bool, account: URL?, process: URL) -> URL {
    isSandboxed ? account ?? process : process
  }

  private static var accountHome: URL? {
    guard let entry = getpwuid(getuid()) else { return nil }
    return URL(filePath: String(cString: entry.pointee.pw_dir), directoryHint: .isDirectory)
  }
}
