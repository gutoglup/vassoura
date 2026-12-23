import Foundation
import Security

/// The few Keychain calls Vassoura needs, over replaceable system functions so
/// tests never touch the person's Keychain.
struct Keychain: Sendable {
  var add: @Sendable (_ query: [String: Any]) -> OSStatus
  var update: @Sendable (_ query: [String: Any], _ changes: [String: Any]) -> OSStatus
  var copy: @Sendable (_ query: [String: Any]) -> (OSStatus, Data?)
  var delete: @Sendable (_ query: [String: Any]) -> OSStatus
  var service = "io.github.gutoglup.Vassoura.ai-key"

  static let system = Self(
    add: { SecItemAdd($0 as CFDictionary, nil) },
    update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
    copy: { query in
      var result: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &result)
      return (status, result as? Data)
    },
    delete: { SecItemDelete($0 as CFDictionary) }
  )

  func save(_ key: APIKey, for provider: KeyedProvider) throws(SecretsError) {
    let value: [String: Any] = [kSecValueData as String: Data(key.reveal().utf8)]
    var query = protectedQuery(provider)
    var item = query.merging(value) { $1 }
    // Never synced, and not restored on another Mac.
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    var status = add(item)
    if status == errSecMissingEntitlement {
      query = loginQuery(provider)
      status = add(query.merging(value) { $1 })
    }
    if status == errSecDuplicateItem {
      status = update(query, value)
    }
    guard status == errSecSuccess else { throw SecretsError(status: status) }
  }

  func read(_ provider: KeyedProvider) throws(SecretsError) -> APIKey? {
    let extra: [String: Any] = [kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    for query in [protectedQuery(provider), loginQuery(provider)] {
      let (status, data) = copy(query.merging(extra) { $1 })
      if status == errSecSuccess, let data { return APIKey(String(bytes: data, encoding: .utf8) ?? "") }
      try expectAbsence(status)
    }
    return nil
  }

  /// Removes the key from both keychains: a build from source may have left one.
  func remove(_ provider: KeyedProvider) throws(SecretsError) {
    for query in [protectedQuery(provider), loginQuery(provider)] {
      let status = delete(query)
      if status != errSecSuccess { try expectAbsence(status) }
    }
  }

  /// The data protection keychain needs a build signed with a team. Without
  /// one, only adding says the entitlement is missing: reading and deleting
  /// just find nothing, so both keychains are always asked.
  private func protectedQuery(_ provider: KeyedProvider) -> [String: Any] {
    loginQuery(provider).merging([kSecUseDataProtectionKeychain as String: true]) { $1 }
  }

  /// Where builds without a team keep the key: only this app reads the item
  /// without asking.
  private func loginQuery(_ provider: KeyedProvider) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: provider.rawValue,
      kSecAttrSynchronizable as String: false,
    ]
  }

  private func expectAbsence(_ status: OSStatus) throws(SecretsError) {
    guard status == errSecItemNotFound || status == errSecMissingEntitlement else {
      throw SecretsError(status: status)
    }
  }
}
