import Foundation

/// What the person chose about AI. The key is not here; it is in the Keychain.
public struct AISettings: Codable, Equatable, Sendable {
  public enum Provider: String, Codable, CaseIterable, Sendable {
    case off
    case apple
    case openAICompatible

    public var title: String {
      switch self {
      case .off: "None"
      case .apple: "Apple on-device model"
      case .openAICompatible: "OpenAI-compatible server"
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

  public init() {}

  public var server: OpenAIServer? {
    OpenAIServer(address: address, model: model, requestsPerScan: requestsPerScan)
  }

  /// True until the person agrees to send to this address.
  public var needsApproval: Bool {
    guard provider == .openAICompatible, let server, server.destination == .otherComputer else { return false }
    return approvedAddress != server.baseURL.absoluteString
  }

  /// A key goes only to the server it was typed for, never to a new one.
  public var isKeyForThisAddress: Bool {
    guard let saved = Self.origin(keyAddress), let current = Self.origin(address) else { return false }
    return saved == current
  }

  /// Where requests go, in words.
  public var destination: String {
    switch provider {
    case .off: "Nowhere"
    case .apple: "On this Mac"
    case .openAICompatible:
      server.map { $0.destination == .thisMac ? "On this Mac" : ($0.baseURL.host() ?? address) } ?? "Nowhere"
    }
  }

  private static func origin(_ address: String?) -> String? {
    guard let address, let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
      let scheme = url.scheme, let host = url.host()
    else { return nil }
    return "\(scheme)://\(host):\(url.port ?? -1)".lowercased()
  }
}
