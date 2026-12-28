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
    case .refusedKey: String(localized: .secretsKeyTestRefusedKey)
    case .unreachable: String(localized: .secretsKeyTestUnreachable)
    case .unknownModel: String(localized: .secretsKeyTestUnknownModel)
    case let .unexpectedAnswer(status): String(localized: .secretsKeyTestUnexpectedAnswer(status: status))
    }
  }
}
