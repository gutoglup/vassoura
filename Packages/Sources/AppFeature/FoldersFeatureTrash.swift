import CleanKit
import ComposableArchitecture

/// "Move to Trash" for the selected folder. CleanKit decides what may go, and
/// moves it: nothing here touches a file.
extension FoldersFeature {
  /// Where "Move to Trash" stands for the selected folder.
  public enum RemovalStatus: Equatable, Sendable {
    /// Asking whether it may be moved.
    case checking
    case available
    case refused(CleanRefusal)
    /// Looking inside before asking to confirm.
    case reviewing
  }

  public struct Removal: Equatable, Sendable {
    public var path: Path
    public var status: RemovalStatus
  }

  /// What the person is asked to confirm.
  public struct Confirmation: Equatable, Identifiable, Sendable {
    public var path: Path
    public var review: FolderReview
    public var explanation: String

    public var id: Path { path }
    public var name: String { path.last ?? "" }
  }

  private struct RemovalCheck: Hashable {}

  func reduceRemoval(_ state: inout State, _ action: Action) -> Effect<Action> {
    switch action {
    case let .removalChecked(path, refusal):
      guard state.removal?.path == path, state.removal?.status == .checking else { return .none }
      state.removal?.status = refusal.map(RemovalStatus.refused) ?? .available
      return .none

    case .checkAgainTapped:
      return checkRemoval(&state)

    case .trashTapped:
      guard let scan = state.scan, state.trashing == nil, state.removal?.status == .available,
        let row = state.rows.first(where: { $0.path == state.removal?.path })
      else { return .none }
      state.removal?.status = .reviewing
      return .run { [cleaner, root = scan.root, path = row.path, url = row.url, status = row.verdict.status] send in
        await send(.trashReviewed(path, cleaner.review(url, root, status)))
      }

    case let .trashReviewed(path, result):
      // Another folder was selected meanwhile: don't ask about this one.
      guard state.removal?.path == path, state.removal?.status == .reviewing else { return .none }
      switch result {
      case let .success(review):
        state.removal?.status = .available
        let explanation = state.rows.first { $0.path == path }?.verdict.explanation ?? ""
        state.confirmation = Confirmation(path: path, review: review, explanation: explanation)
      case let .failure(refusal):
        state.removal?.status = .refused(refusal)
      }
      return .none

    default:
      return reduceMove(&state, action)
    }
  }

  /// What happens from the confirmation on.
  private func reduceMove(_ state: inout State, _ action: Action) -> Effect<Action> {
    switch action {
    case .trashCancelled:
      state.confirmation = nil
      return .none

    // Only the confirmation leads here.
    case .trashConfirmed:
      guard let confirmation = state.confirmation, state.trashing == nil else { return .none }
      state.confirmation = nil
      state.trashing = confirmation.path
      return .run { [cleaner] send in
        await send(.trashFinished(confirmation.path, cleaner.trash(confirmation.review)))
      }

    case let .trashFinished(path, outcome):
      state.trashing = nil
      if let refusal = outcome.refusal {
        state.trashFailure = refusal
        return checkRemoval(&state)
      }
      forget(path, &state)
      return .send(.delegate(.trashed(path)))

    case .trashFailureDismissed:
      state.trashFailure = nil
      return .none

    default:
      return .none
    }
  }

  /// Asks CleanKit about the selected folder. It only asks: nothing is moved
  /// without the confirmation.
  func checkRemoval(_ state: inout State) -> Effect<Action> {
    guard let scan = state.scan, let row = state.rows.first(where: { $0.path == state.selection }) else {
      state.removal = nil
      return .cancel(id: RemovalCheck())
    }
    state.removal = Removal(path: row.path, status: .checking)
    return .run { [cleaner, root = scan.root, path = row.path, url = row.url] send in
      await send(.removalChecked(path, cleaner.refusalToTrash(url, root)))
    }
    .cancellable(id: RemovalCheck(), cancelInFlight: true)
  }

  /// Drops what was known about a folder that is gone, and everything in it.
  private func forget(_ path: Path, _ state: inout State) {
    let isGone = { (other: Path) in other.starts(with: path) }
    state.sweepable?.removeAll { isGone($0.path) }
    state.nameSearch?.matches.removeAll { isGone($0.path) }
    state.projects = state.projects.filter { !isGone($0.key) }
    state.buildProjects = state.buildProjects.filter { !isGone($0.key) }
    state.children = state.children.filter { !isGone($0.key) }
    state.expanded = state.expanded.filter { !isGone($0) }
    state.revealed = state.revealed.filter { !isGone($0) }
    if state.selection.map(isGone) == true {
      state.selection = nil
      state.removal = nil
    }
    rebuild(&state)
  }
}
