import Foundation
import Network

/// Where an OpenAI-compatible server is and what to ask it for: Ollama,
/// LM Studio, OpenAI and others. The key is not here; it stays in the Keychain.
public struct OpenAIServer: Codable, Equatable, Sendable {
  public static let defaultRequestsPerScan = 20
  /// A local model can take a while to load before its first answer.
  public static let defaultTimeout: TimeInterval = 120

  /// Where the folder card goes, for the settings to say so.
  public enum Destination: Equatable, Sendable {
    case thisMac
    case otherComputer
  }

  /// Up to the version, such as `http://localhost:11434/v1`.
  public let baseURL: URL
  public let model: String
  public let requestsPerScan: Int
  public let timeout: TimeInterval

  /// `nil` without a model, or when the address is not a plain web address.
  public init?(
    address: String, model: String,
    requestsPerScan: Int = defaultRequestsPerScan, timeout: TimeInterval = defaultTimeout
  ) {
    let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      !model.isEmpty,
      let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
      let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
      url.host()?.isEmpty == false,
      // A password in the address would be a key kept outside the Keychain.
      url.user() == nil, url.password() == nil, url.query() == nil, url.fragment() == nil
    else { return nil }
    baseURL = url
    self.model = model
    self.requestsPerScan = max(requestsPerScan, 0)
    self.timeout = max(timeout, 1)
  }

  /// Only a loopback address counts as this Mac. A name or an address on the
  /// local network leaves it. What the server does next can't be seen from here.
  public var destination: Destination {
    let host = (baseURL.host(percentEncoded: false) ?? "").lowercased()
      .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    let isLoopback =
      host == "localhost" || IPv4Address(host)?.rawValue.first == 127 || IPv6Address(host) == .loopback
    return isLoopback ? .thisMac : .otherComputer
  }

  /// Tells cached answers apart.
  public var cacheName: String {
    "openai-compatible/\(baseURL.absoluteString)/\(model)"
  }
}
