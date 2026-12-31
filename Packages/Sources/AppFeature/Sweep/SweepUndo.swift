import CleanKit
import ComposableArchitecture
import Foundation

extension SweepFeature {
  /// Puts back what a run moved to the Trash, and says why for each item that could not go back.
  func putBack(_ run: Run) -> Effect<Action> {
    let moved = run.cleaned.compactMap { report -> CleanRecord? in
      guard let trashed = report.outcome.trashed else { return nil }
      return CleanRecord(
        date: Date(), path: report.planned.item.url.path(percentEncoded: false), result: .movedToTrash,
        freedBytes: 0, trashedBytes: report.outcome.trashedBytes, note: nil, trashed: trashed)
    }
    return .run { [cleaner] send in
      var notes: [String] = []
      for record in moved {
        if case .failure(let refusal) = await cleaner.putBack(record) {
          notes.append("\(URL(filePath: record.path).lastPathComponent): \(HistoryFeature.message(for: refusal))")
        }
      }
      await send(.undoFinished(notes))
    }
  }
}
