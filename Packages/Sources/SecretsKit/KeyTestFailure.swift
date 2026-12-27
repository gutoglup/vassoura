import Foundation

/// Why "Test" failed, in words for the person. It carries no text from the
/// request or the answer, which could repeat the key.
public enum KeyTestFailure: Error, Equatable, Sendable, LocalizedError {
  case refusedKey
  case unreachable
  case unknownModel
  case unexpectedAnswer(status: Int)

  /// `nil` when the answer is a success.
  public init?(httpStatus: Int) {
    switch httpStatus {
    case 200..<300: return nil
    case 401, 403: self = .refusedKey
    default: self = .unexpectedAnswer(status: httpStatus)
    }
  }

  public var errorDescription: String? {
    switch self {
    case .refusedKey: String(localized: "The provider refused this key. Check that it is complete and still active.")
    case .unreachable: String(localized: "The server did not answer. Check the address and that the server is running.")
    case .unknownModel: String(localized: "The server doesn't have a model with this name. Choose one from the list.")
    case let .unexpectedAnswer(status): String(localized: """
      The server answered with an error (\(status)). Try again later.
      """)
    }
  }
}
