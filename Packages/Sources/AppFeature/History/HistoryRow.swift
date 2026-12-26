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
        return String(localized: "Cleanup, \(cleaned) of \(items.count) items")
      }
      return cleaned == 1
        ? String(localized: "Cleanup, 1 item")
        : String(localized: "Cleanup, \(cleaned) items")
    case .scan:
      return String(localized: "Scan")
    }
  }

  private var subtitle: String {
    switch entry.kind {
    case let .cleanup(items):
      let trashed = items.reduce(0) { $0 + $1.trashedBytes }
      return trashed > 0
        ? String(localized: "\(size(trashed)) moved to the Trash")
        : String(localized: "Nothing went to the Trash")
    case let .scan(scan, _):
      var text = String(localized: "\(size(scan.totalBytes)) scanned")
      if let sweepable = scan.sweepableBytes {
        text += ", " + String(localized: "\(size(sweepable)) could be swept")
      }
      if scan.unreadableCount > 0 { text += ", " + String(localized: "some folders unreadable") }
      return text
    }
  }

  private var figure: String {
    switch entry.kind {
    case let .cleanup(items):
      return String(localized: "\(size(items.reduce(0) { $0 + $1.freedBytes })) freed")
    case let .scan(scan, previous):
      guard let previous else { return String(localized: "First scan") }
      let delta = scan.totalBytes - previous.totalBytes
      return delta < 0
        ? String(localized: "\(size(abs(delta))) less")
        : String(localized: "\(size(abs(delta))) more")
    }
  }

  @ViewBuilder
  private var details: some View {
    switch entry.kind {
    case let .cleanup(items):
      ForEach(Array(items.enumerated()), id: \.offset) { _, item in
        CleanedItemRow(item: item)
      }
    case let .scan(_, previous):
      if previous == nil {
        Text("There is no earlier scan to compare with.").detailStyle()
      } else if let changes = store.changes[entry.id] {
        let largest = (changes.grew + changes.shrank).sorted { abs($0.delta) > abs($1.delta) }.prefix(5)
        if largest.isEmpty {
          Text("No folder changed by 0.1 GB or more.").detailStyle()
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
  let item: CleanedItem

  var body: some View {
    HStack {
      VStack(alignment: .leading) {
        Text(item.name)
        Text(item.detail).detailStyle().textSelection(.enabled)
      }
      Spacer()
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
    case .movedToTrash: (String(localized: "Moved to Trash"), "trash")
    case .officialCommand: (String(localized: "Official command"), "terminal")
    case .deletedPermanently: (String(localized: "Deleted permanently"), "exclamationmark.triangle")
    case .notCleaned: (String(localized: "Not cleaned"), "pause.circle")
    }
  }
}
