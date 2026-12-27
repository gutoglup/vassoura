/// Well known OpenAI-compatible services, so their address needn't be typed.
public enum ServicePreset: String, CaseIterable, Equatable, Sendable {
  case ollama
  case lmStudio
  case openAI
  case openRouter
  case custom

  /// `nil` for `custom`, whose address the person types.
  public var address: String? {
    switch self {
    case .ollama: "http://localhost:11434/v1"
    case .lmStudio: "http://localhost:1234/v1"
    case .openAI: "https://api.openai.com/v1"
    case .openRouter: "https://openrouter.ai/api/v1"
    case .custom: nil
    }
  }

  public init(address: String) {
    var trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    while trimmed.hasSuffix("/") { trimmed.removeLast() }
    self = Self.allCases.first { $0.address == trimmed } ?? .custom
  }
}
