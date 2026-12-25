import Dependencies
import DependenciesMacros
import Foundation

/// The providers that take a key.
public enum KeyedProvider: String, CaseIterable, Sendable {
  case openAICompatible = "openai-compatible"
  case anthropic
}

/// The system's status code and nothing else.
public struct SecretsError: Error, Equatable, Sendable, LocalizedError {
  public let status: Int32

  public var errorDescription: String? {
    String(localized: "The Keychain could not be used (error \(status)).")
  }
}

/// The only place a key is kept: the macOS Keychain.
@DependencyClient
public struct SecretsClient: Sendable {
  public var save: @Sendable (_ key: APIKey, _ provider: KeyedProvider) throws -> Void
  public var read: @Sendable (_ provider: KeyedProvider) throws -> APIKey?
  public var remove: @Sendable (_ provider: KeyedProvider) throws -> Void
}

extension SecretsClient: DependencyKey {
  public static var liveValue: Self { Self(keychain: .system) }
  public static let testValue = Self()

  init(keychain: Keychain) {
    self.init(
      save: { try keychain.save($0, for: $1) },
      read: { try keychain.read($0) },
      remove: { try keychain.remove($0) }
    )
  }
}

extension DependencyValues {
  public var secrets: SecretsClient {
    get { self[SecretsClient.self] }
    set { self[SecretsClient.self] = newValue }
  }
}
