import Foundation

/// A provider's guess about a folder. It informs the person and nothing else:
/// no answer selects or removes anything.
public struct Classification: Decodable, Equatable, Sendable {
  public enum Kind: String, Decodable, Sendable {
    case cache, build, log, model, userData, unknown

    /// A word the app does not know is `unknown`, not a failed answer.
    public init(from decoder: any Decoder) throws {
      let word = try decoder.singleValueContainer().decode(String.self)
      self = Self(rawValue: word) ?? .unknown
    }
  }

  /// Longest explanation that is kept.
  public static let explanationLimit = 300

  public let owner: String?
  public let kind: Kind
  public let isSafeToDelete: Bool
  /// From 0 to 1.
  public let confidence: Double
  /// One line of plain text.
  public let explanation: String

  /// Providers write these values, so they are tidied here and nowhere else.
  public init(owner: String?, kind: Kind, isSafeToDelete: Bool, confidence: Double, explanation: String) {
    let owner = owner.map(Self.line)
    self.owner = owner?.isEmpty == true ? nil : owner
    self.kind = kind
    self.isSafeToDelete = isSafeToDelete
    self.confidence = confidence.isFinite ? min(max(confidence, 0), 1) : 0
    self.explanation = String(Self.line(explanation).prefix(Self.explanationLimit))
  }

  private enum CodingKeys: String, CodingKey {
    case owner, kind, confidence, explanation
    case isSafeToDelete = "safeToDelete"
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      owner: try values.decodeIfPresent(String.self, forKey: .owner),
      kind: try values.decode(Kind.self, forKey: .kind),
      isSafeToDelete: try values.decode(Bool.self, forKey: .isSafeToDelete),
      confidence: try values.decode(Double.self, forKey: .confidence),
      explanation: try values.decode(String.self, forKey: .explanation)
    )
  }

  private static func line(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
