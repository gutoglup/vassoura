import Foundation
import SecretsKit

/// What the person chose about AI. The key is not here; it is in the Keychain.
public struct AISettings: Codable, Equatable, Sendable {
  public enum Provider: String, Codable, CaseIterable, Sendable {
    case off
    case apple
    case openAICompatible
    case anthropic

    public var title: String {
      switch self {
      case .off: String(localized: .aiProviderNone)
      case .apple: String(localized: .aiProviderApple)
      case .openAICompatible: String(localized: .aiProviderOpenAICompatible)
      case .anthropic: "Anthropic"
      }
    }

    /// Where its key is kept, for the ones that take a key.
    var keyed: KeyedProvider? {
      switch self {
      case .off, .apple: nil
      case .openAICompatible: .openAICompatible
      case .anthropic: .anthropic
      }
    }
  }

  public var provider: Provider = .off
  public var address = "http://localhost:11434/v1"
  public var model = ""
  public var requestsPerScan = OpenAIServer.defaultRequestsPerScan
  /// The other computer the person agreed to send to.
  public var approvedAddress: String?
  /// The address the saved key was typed for.
  public var keyAddress: String?
  /// Optional, so that settings saved before it existed are still read.
  public var anthropicModel: String?

  public init() {}

  public var server: OpenAIServer? {
    OpenAIServer(address: address, model: model, requestsPerScan: requestsPerScan)
  }

  public var claudeModel: String { anthropicModel ?? AnthropicProvider.defaultModel }

  /// What the person approves by sending: `nil` when nothing leaves the Mac.
  public var approvalAddress: String? {
    switch provider {
    case .off, .apple: nil
    case .openAICompatible:
      server.flatMap { $0.destination == .otherComputer ? $0.baseURL.absoluteString : nil }
    case .anthropic: "https://api.anthropic.com"
    }
  }

  /// True until the person agrees to send to this address.
  public var needsApproval: Bool {
    approvalAddress != nil && approvedAddress != approvalAddress
  }

  /// A key goes only to the server it was typed for, never to a new one.
  public var isKeyForThisAddress: Bool {
    guard let saved = Self.origin(keyAddress), let current = Self.origin(address) else { return false }
    return saved == current
  }

  /// Where requests go, in words.
  public var destination: String {
    switch provider {
    case .off: String(localized: .aiDestinationNowhere)
    case .apple: String(localized: .aiDestinationThisMac)
    case .anthropic: "api.anthropic.com"
    case .openAICompatible:
      server.map {
        $0.destination == .thisMac ? String(localized: .aiDestinationThisMac) : ($0.baseURL.host() ?? address)
      } ?? String(localized: .aiDestinationNowhere)
    }
  }

  private static func origin(_ address: String?) -> String? {
    guard let address, let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
      let scheme = url.scheme, let host = url.host()
    else { return nil }
    return "\(scheme)://\(host):\(url.port ?? -1)".lowercased()
  }
}
