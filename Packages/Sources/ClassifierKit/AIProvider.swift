import Dependencies

/// Explains folders that no rule recognizes. Every provider sits behind this.
/// A provider only classifies; it never touches the disk.
public protocol AIProvider: Sendable {
  func classify(_ card: FolderCard) async throws -> Classification
}

public enum ClassifierError: Error, Equatable, Sendable {
  /// The person has not chosen a provider.
  case noProvider
  /// The fake provider has nothing recorded for this folder.
  case noRecordedAnswer
  /// The chosen provider can't be used on this Mac right now.
  case providerUnavailable
  /// The provider declined this folder.
  case noAnswer
  /// This scan already made all the requests the person allows.
  case requestLimitReached
  /// A key is never sent unencrypted to another computer.
  case insecureAddress
  /// The provider needs a key and none is saved.
  case missingKey
}

/// "None", the choice after install: nothing is sent and nothing is guessed.
public struct NoProvider: AIProvider {
  public init() {}

  public func classify(_ card: FolderCard) async throws -> Classification {
    throw ClassifierError.noProvider
  }
}

private enum AIProviderKey: DependencyKey {
  static let liveValue: any AIProvider = NoProvider()
  static var previewValue: any AIProvider { FakeProvider.recorded }
  static let testValue: any AIProvider = NoProvider()
}

extension DependencyValues {
  /// The provider the person chose.
  public var aiProvider: any AIProvider {
    get { self[AIProviderKey.self] }
    set { self[AIProviderKey.self] = newValue }
  }
}
