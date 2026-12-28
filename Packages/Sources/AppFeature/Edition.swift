import Foundation

/// Which build of the app is running. Each one has its own icon; Settings names
/// it too, so nobody depends on recognising the icon.
enum Edition: Equatable, CaseIterable {
  case development
  case appStore
  case direct

  /// Only the App Store edition is sandboxed. A debug build is for development
  /// whether or not it is.
  static func current(isDebug: Bool = isDebugBuild, isSandboxed: Bool) -> Self {
    if isDebug { return .development }
    return isSandboxed ? .appStore : .direct
  }

  static var isDebugBuild: Bool {
    #if DEBUG
      true
    #else
      false
    #endif
  }

  var title: String {
    switch self {
    case .development: String(localized: .settingsEditionDevelopment)
    case .appStore: String(localized: .settingsEditionAppStore)
    case .direct: String(localized: .settingsEditionDirect)
    }
  }
}
