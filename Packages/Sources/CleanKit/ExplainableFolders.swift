import Dependencies
import DependenciesMacros
import Foundation
import RulesKit

/// Which folders may be described to an AI provider: real folders in the home
/// folder that are neither protected nor the person's data, nor hold any.
@DependencyClient
public struct ExplainableFoldersClient: Sendable {
  public var allows: @Sendable (_ folder: URL) -> Bool = { _ in false }
}

extension ExplainableFoldersClient: DependencyKey {
  public static var liveValue: Self { Self(home: FileManager.default.homeDirectoryForCurrentUser) }
  public static let testValue = Self()

  init(home: URL) {
    let protection = Protection(home: home, userDataFolders: UserData.folders(home: home))
    self.init(allows: { (try? protection.check($0)) != nil })
  }
}

extension DependencyValues {
  public var explainableFolders: ExplainableFoldersClient {
    get { self[ExplainableFoldersClient.self] }
    set { self[ExplainableFoldersClient.self] = newValue }
  }
}
