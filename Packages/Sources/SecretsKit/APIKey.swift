/// A provider key. It prints as `<redacted>` wherever it ends up by accident,
/// and it is not `Codable`, so it can't be written into a file or a report.
public struct APIKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible,
  CustomReflectable {
  private let value: String

  /// `nil` when there is nothing but spaces. A pasted key often brings some.
  public init?(_ text: String) {
    let value = String(text.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
    guard !value.isEmpty else { return nil }
    self.value = value
  }

  /// Only for the request to the provider and for the Keychain.
  public func reveal() -> String { value }

  public var description: String { "<redacted>" }
  public var debugDescription: String { description }
  public var customMirror: Mirror { Mirror(self, children: []) }
}
