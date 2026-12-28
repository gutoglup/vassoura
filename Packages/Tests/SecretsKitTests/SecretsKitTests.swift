import Foundation
@testable import SecretsKit
import Security
import Synchronization
import Testing

private let secret = "sk-test-not-a-real-key"

/// Both keychains in memory. Like macOS, a build without the entitlement is told
/// so only when adding to the data protection one: the rest finds nothing there.
private final class FakeKeychain: Sendable {
  struct Contents: Sendable {
    var items: [String: Data] = [:]
    var accessible: String?
  }

  let contents = Mutex(Contents())

  func keychain(hasEntitlement: Bool) -> Keychain {
    @Sendable func isProtected(_ query: [String: Any]) -> Bool {
      query[kSecUseDataProtectionKeychain as String] != nil
    }
    @Sendable func name(_ query: [String: Any]) -> String {
      let account = query[kSecAttrAccount as String] as? String ?? ""
      return isProtected(query) ? "protected/\(account)" : "login/\(account)"
    }
    @Sendable func isHidden(_ query: [String: Any]) -> Bool { !hasEntitlement && isProtected(query) }
    return Keychain(
      add: { item in
        if isHidden(item) { return errSecMissingEntitlement }
        let data = item[kSecValueData as String] as? Data
        let accessible = item[kSecAttrAccessible as String] as? String
        let name = name(item)
        return self.contents.withLock {
          if $0.items[name] != nil { return errSecDuplicateItem }
          $0.items[name] = data
          $0.accessible = accessible
          return errSecSuccess
        }
      },
      update: { query, changes in
        let name = name(query)
        let data = changes[kSecValueData as String] as? Data
        self.contents.withLock { $0.items[name] = data }
        return errSecSuccess
      },
      copy: { query in
        let name = name(query)
        let data = isHidden(query) ? nil : self.contents.withLock { $0.items[name] }
        return (data == nil ? errSecItemNotFound : errSecSuccess, data)
      },
      delete: { query in
        if isHidden(query) { return errSecItemNotFound }
        let name = name(query)
        return self.contents.withLock { $0.items.removeValue(forKey: name) == nil ? errSecItemNotFound : errSecSuccess }
      }
    )
  }
}

struct KeychainTests {
  @Test(arguments: [true, false])
  func savesReplacesReadsAndRemoves(hasEntitlement: Bool) throws {
    let client = SecretsClient(keychain: FakeKeychain().keychain(hasEntitlement: hasEntitlement))
    #expect(try client.read(.anthropic) == nil)
    try client.save(#require(APIKey("old")), .anthropic)
    try client.save(#require(APIKey(secret)), .anthropic)
    #expect(try client.read(.anthropic)?.reveal() == secret)
    #expect(try client.read(.openAICompatible) == nil)
    try client.remove(.anthropic)
    try client.remove(.anthropic)
    #expect(try client.read(.anthropic) == nil)
  }

  @Test func keepsTheKeyOnThisMacWhenSigned() throws {
    let fake = FakeKeychain()
    try fake.keychain(hasEntitlement: true).save(#require(APIKey(secret)), for: .anthropic)
    let accessible = fake.contents.withLock { $0.accessible }
    #expect(accessible == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
  }

  @Test func removesAlsoWhatABuildFromSourceLeft() throws {
    let fake = FakeKeychain()
    let key = try #require(APIKey(secret))
    try fake.keychain(hasEntitlement: false).save(key, for: .anthropic)
    let signed = fake.keychain(hasEntitlement: true)
    #expect(try signed.read(.anthropic) == key)
    try signed.save(key, for: .anthropic)
    try signed.remove(.anthropic)
    #expect(fake.contents.withLock { $0.items.isEmpty })
  }

  @Test func reportsOnlyTheStatusOfAFailure() throws {
    var keychain = FakeKeychain().keychain(hasEntitlement: true)
    keychain.add = { _ in errSecInteractionNotAllowed }
    let key = try #require(APIKey(secret))
    #expect(throws: SecretsError(status: errSecInteractionNotAllowed)) {
      try keychain.save(key, for: .anthropic)
    }
  }
}

struct LeakTests {
  private struct Settings {
    var key: APIKey
  }

  /// Every way a value usually reaches a log, an error message or a report.
  @Test func theKeyNeverShowsAsText() throws {
    let key = try #require(APIKey(secret))
    var dumped = ""
    dump(Settings(key: key), to: &dumped)
    let texts = [
      "\(key)", String(describing: key), String(reflecting: key), String(reflecting: Settings(key: key)),
      "\([key])", dumped,
    ]
    for text in texts {
      #expect(!text.contains(secret), "\(text)")
    }
    #expect(!(key as Any is any Encodable))
  }

  @Test func errorMessagesCarryNoKey() {
    let failures: [any Error] = [
      KeyTestFailure.refusedKey, KeyTestFailure.unreachable, KeyTestFailure.unexpectedAnswer(status: 500),
      SecretsError(status: errSecAuthFailed),
    ]
    for failure in failures {
      #expect(!"\(failure) \(failure.localizedDescription)".contains(secret))
    }
  }

  @Test func errorMessagesAreSentencesNotKeys() {
    let failures: [any Error] = [
      KeyTestFailure.refusedKey, KeyTestFailure.unreachable, KeyTestFailure.unknownModel,
      KeyTestFailure.unexpectedAnswer(status: 500), SecretsError(status: errSecAuthFailed),
    ]
    for failure in failures {
      // A lookup that fails shows the key, or only the argument.
      #expect(!failure.localizedDescription.hasPrefix("secrets."))
      #expect(failure.localizedDescription.contains(" "))
    }
  }

  @Test func ignoresSpacesAroundAPastedKey() {
    #expect(APIKey("  \(secret)\n")?.reveal() == secret)
    #expect(APIKey(" \n ") == nil)
  }

  @Test func explainsTheAnswerOfATest() {
    #expect(KeyTestFailure(httpStatus: 200) == nil)
    #expect(KeyTestFailure(httpStatus: 401) == .refusedKey)
    #expect(KeyTestFailure(httpStatus: 500) == .unexpectedAnswer(status: 500))
  }
}

/// Uses the real Keychain, under a name of its own, so it only runs on request:
/// `VASSOURA_KEYCHAIN_TESTS=1 swift test --package-path Packages --filter RealKeychain`
struct RealKeychainTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["VASSOURA_KEYCHAIN_TESTS"] == "1"))
  func savesAndRemovesForReal() throws {
    var keychain = Keychain.system
    keychain.service = "io.github.gutoglup.Vassoura.tests"
    let client = SecretsClient(keychain: keychain)
    defer { try? client.remove(.anthropic) }
    try client.save(#require(APIKey("old")), .anthropic)
    try client.save(#require(APIKey(secret)), .anthropic)
    #expect(try client.read(.anthropic)?.reveal() == secret)
    try client.remove(.anthropic)
    #expect(try client.read(.anthropic) == nil)
  }
}
