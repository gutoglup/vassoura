import Synchronization

/// Hands the answers to whoever is reading. Each reader gets its own stream:
/// cancelling the task that reads an `AsyncStream` ends that stream for good.
final class AlertResponses: Sendable {
  private struct State {
    var readers: [Int: AsyncStream<AlertResponse>.Continuation] = [:]
    var nextID = 0
    /// Answers that came while nobody was reading, for the next reader.
    var unread: [AlertResponse] = []
  }

  private let state = Mutex(State())

  func stream() -> AsyncStream<AlertResponse> {
    let (stream, continuation) = AsyncStream.makeStream(of: AlertResponse.self)
    let id = state.withLock { state in
      state.nextID += 1
      state.readers[state.nextID] = continuation
      for response in state.unread { continuation.yield(response) }
      state.unread = []
      return state.nextID
    }
    // Set outside the lock: it runs at once if the stream has already ended.
    continuation.onTermination = { [weak self] _ in
      self?.state.withLock { $0.readers[id] = nil }
    }
    return stream
  }

  func send(_ response: AlertResponse) {
    state.withLock { state in
      var wasRead = false
      for reader in state.readers.values {
        if case .enqueued = reader.yield(response) { wasRead = true }
      }
      if !wasRead { state.unread.append(response) }
    }
  }
}
