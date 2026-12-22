import Dependencies
import DependenciesMacros
import Foundation

/// Scans a folder tree. Cancel the task that iterates the stream to stop the scan.
@DependencyClient
public struct ScanClient: Sendable {
  /// Emits `.progress` a few times per second, then one `.finished` event.
  /// Fails with `ScanError.rootNotReadable` if the root itself cannot be read.
  public var scan: @Sendable (_ request: ScanRequest) -> AsyncThrowingStream<ScanEvent, any Error> = { _ in
    AsyncThrowingStream { $0.finish() }
  }
}

extension ScanClient: DependencyKey {
  public static let liveValue = Self(
    scan: { request in
      AsyncThrowingStream { continuation in
        let task = Task.detached(priority: .utility) {
          do {
            let scanner = Scanner(request: request) { continuation.yield(.progress($0)) }
            continuation.yield(.finished(try await scanner.run()))
            continuation.finish()
          } catch {
            continuation.finish(throwing: error)
          }
        }
        continuation.onTermination = { _ in task.cancel() }
      }
    }
  )

  public static let testValue = Self()
}

extension DependencyValues {
  public var scanClient: ScanClient {
    get { self[ScanClient.self] }
    set { self[ScanClient.self] = newValue }
  }
}
