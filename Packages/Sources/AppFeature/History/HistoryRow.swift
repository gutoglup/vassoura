import ComposableArchitecture
import DesignSystem
import ScanKit
import SwiftUI

/// A cleanup or a scan. It opens to its items, or to what changed.
struct HistoryRow: View {
  let store: StoreOf<HistoryFeature>
  let entry: HistoryEntry

  var body: some View {
    DisclosureGroup(
      isExpanded: Binding(
        get: { store.expanded.contains(entry.id) },
        set: { _ in store.send(.rowToggled(entry.id)) }
      )
    ) {
      details
    } label: {
      HStack {
        Image(systemName: isCleanup ? "trash" : "magnifyingglass")
          .frame(width: 24)
          .accessibilityHidden(true)
        VStack(alignment: .leading) {
          Text(title).font(.headline)
          Text(subtitle).detailStyle()
        }
        Spacer()
        Text(figure).bold().monospacedDigit()
        Text(entry.date, format: .dateTime.hour().minute())
          .detailStyle()
          .frame(width: 70, alignment: .trailing)
      }
    }
  }

  private var isCleanup: Bool {
    if case .cleanup = entry.kind { true } else { false }
  }

  private var title: String {
    switch entry.kind {
    case let .cleanup(items):
      let cleaned = items.filter { $0.result != .notCleaned }.count
      if cleaned < items.count {
        return String(localized: .historyRowCleanupPartial(cleaned: cleaned, total: items.count))
      }
      return String(localized: .historyRowCleanupCount(count: cleaned))
    case .scan:
      return String(localized: .historyRowScanTitle)
    }
  }

  private var subtitle: String {
    switch entry.kind {
    case let .cleanup(items):
      let trashed = items.reduce(0) { $0 + $1.trashedBytes }
      return trashed > 0
        ? String(localized: .historyRowCleanupTrashed(size: size(trashed)))
        : String(localized: .historyRowCleanupNothingTrashed)
    case let .scan(scan, _):
      var text = String(localized: .historyRowScanScanned(size: size(scan.totalBytes)))
      if let sweepable = scan.sweepableBytes {
        let next = String(localized: .historyRowScanSweepable(size: size(sweepable)))
        text = String(localized: .historyRowScanJoined(text: text, next: next))
      }
      if scan.unreadableCount > 0 {
        text = String(localized: .historyRowScanJoined(text: text, next: String(localized: .historyRowScanUnreadable)))
      }
      return text
    }
  }

  private var figure: String {
    switch entry.kind {
    case let .cleanup(items):
      return String(localized: .historyRowCleanupFreed(size: size(items.reduce(0) { $0 + $1.freedBytes })))
    case let .scan(scan, previous):
      guard let previous else { return String(localized: .historyRowScanFirst) }
      let delta = scan.totalBytes - previous.totalBytes
      return delta < 0
        ? String(localized: .historyRowScanLess(size: size(abs(delta))))
        : String(localized: .historyRowScanMore(size: size(abs(delta))))
    }
  }

  @ViewBuilder
  private var details: some View {
    switch entry.kind {
    case let .cleanup(items):
      let restorable = items.compactMap(\.putBack)
      if restorable.count > 1 {
        HStack {
          Spacer()
          Button(.historyPutBackAll) { store.send(.putBackAll(restorable)) }
            .controlSize(.small)
        }
      }
      ForEach(Array(items.enumerated()), id: \.offset) { _, item in
        CleanedItemRow(store: store, item: item)
      }
    case let .scan(_, previous):
      if previous == nil {
        Text(.historyRowScanNoEarlier).detailStyle()
      } else if let changes = store.changes[entry.id] {
        let largest = (changes.grew + changes.shrank).sorted { abs($0.delta) > abs($1.delta) }.prefix(5)
        if largest.isEmpty {
          Text(.historyRowScanUnchanged).detailStyle()
        }
        ForEach(largest) { ChangeRow(change: $0) }
      } else {
        ProgressView().controlSize(.small)
      }
    }
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }
}

private struct CleanedItemRow: View {
  let store: StoreOf<HistoryFeature>
  let item: CleanedItem

  var body: some View {
    HStack {
      VStack(alignment: .leading) {
        Text(item.name)
        Text(item.detail).detailStyle().textSelection(.enabled)
        if let note = item.putBack.flatMap({ store.putBackNotes[$0.path] }) {
          Text(note).detailStyle().foregroundStyle(Palette.destructive)
        }
      }
      Spacer()
      if let record = item.putBack {
        Button(.historyPutBackButton) { store.send(.putBackTapped(record)) }
          .controlSize(.small)
      }
      Label(label.0, systemImage: label.1)
        .foregroundStyle(
          item.result == .deletedPermanently ? AnyShapeStyle(Palette.destructive) : AnyShapeStyle(.secondary)
        )
      // A folder left alone was not measured.
      Text(item.result == .notCleaned ? "" : item.bytes.formatted(.byteCount(style: .file)))
        .monospacedDigit()
        .frame(width: 90, alignment: .trailing)
    }
  }

  private var label: (String, String) {
    switch item.result {
    case .movedToTrash: (String(localized: .historyRowItemTrashed), "trash")
    case .officialCommand: (String(localized: .historyRowItemCommand), "terminal")
    case .deletedPermanently: (String(localized: .historyRowItemDeleted), "exclamationmark.triangle")
    case .notCleaned: (String(localized: .historyRowItemNotCleaned), "pause.circle")
    case .putBack: (String(localized: .historyRowItemPutBack), "arrow.uturn.backward")
    }
  }
}
