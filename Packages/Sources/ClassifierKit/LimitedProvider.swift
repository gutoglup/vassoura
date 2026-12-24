/// Stops asking `provider` after `limit` requests. Make one for each scan, and
/// put it inside `CachedProvider` so remembered answers don't count.
public actor LimitedProvider: AIProvider {
  private let provider: any AIProvider
  private var remaining: Int

  public init(_ provider: any AIProvider, limit: Int) {
    self.provider = provider
    remaining = limit
  }

  public func classify(_ card: FolderCard) async throws -> Classification {
    // A request that fails was still made, so it counts.
    guard remaining > 0 else { throw ClassifierError.requestLimitReached }
    remaining -= 1
    return try await provider.classify(card)
  }
}
