import Foundation
import SecretsKit

/// How the providers talk to a server. Failures carry no text from the request
/// or the answer.
enum HTTP {
  typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

  static func answer(to request: URLRequest, send: Transport) async throws -> Data {
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await send(request)
    } catch {
      // A cancelled scan is not a server that failed.
      try Task.checkCancellation()
      throw KeyTestFailure.unreachable
    }
    guard let status = (response as? HTTPURLResponse)?.statusCode else { throw KeyTestFailure.unreachable }
    if let failure = KeyTestFailure(httpStatus: status) { throw failure }
    return data
  }

  /// Keeps nothing on disk and follows no redirect.
  static func transport(timeout: TimeInterval, usesProxies: Bool = true) -> Transport {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForResource = timeout
    if !usesProxies { configuration.connectionProxyDictionary = [:] }
    let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    return { try await session.data(for: $0) }
  }
}

/// A redirect could take the card, or the key, somewhere the person did not choose.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    nil
  }
}
