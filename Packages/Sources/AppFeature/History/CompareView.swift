import ComposableArchitecture
import DesignSystem
import ScanKit
import SwiftUI

/// What grew and what shrank between two scans.
struct CompareView: View {
  let store: StoreOf<HistoryFeature>

  var body: some View {
    if let compare = store.compare {
      VStack(alignment: .leading, spacing: 0) {
        header(compare)
        Divider()
        list(compare.comparison)
        Divider()
        BottomBar {
          Text(.compareHiddenDetail).detailStyle()
          Spacer()
        }
      }
    }
  }

  private func header(_ compare: HistoryFeature.Compare) -> some View {
    let delta = compare.to.totalBytes - compare.from.totalBytes
    let change = abs(delta).formatted(.byteCount(style: .file))
    return VStack(alignment: .leading, spacing: Spacing.medium) {
      HStack {
        Heading(
          delta < 0
            ? String(localized: .compareTotalLess(size: change, date: day(compare.from)))
            : String(localized: .compareTotalMore(size: change, date: day(compare.from))),
          subtitle: summary(compare)
        )
        Spacer()
        Button(.compareBackButton) { store.send(.backTapped) }
      }
      HStack {
        picker(String(localized: .comparePickerFromLabel), selected: compare.from.id) { store.send(.fromSelected($0)) }
        picker(String(localized: .comparePickerToLabel), selected: compare.to.id) { store.send(.toSelected($0)) }
      }
      if compare.from.unreadableCount > 0 || compare.to.unreadableCount > 0 {
        Text(.compareUnreadableDetail)
          .detailStyle()
      }
    }
    .padding(Spacing.large)
  }

  private func summary(_ compare: HistoryFeature.Compare) -> String {
    let before = compare.from.totalBytes.formatted(.byteCount(style: .file))
    let after = compare.to.totalBytes.formatted(.byteCount(style: .file))
    var text = String(localized: .compareTotalDetail(before: before, after: after, date: day(compare.to)))
    if let name = compare.comparison?.grew.first?.path.last {
      text += " " + String(localized: .compareHeadlineGrew(name: name))
    }
    return text
  }

  private func picker(_ title: String, selected: Int64, select: @escaping (Int64) -> Void) -> some View {
    Picker(title, selection: Binding(get: { selected }, set: select)) {
      ForEach(store.scans) { scan in
        Text(scan.finishedAt, format: .dateTime.month(.wide).day().hour().minute()).tag(scan.id)
      }
    }
    .fixedSize()
  }

  @ViewBuilder
  private func list(_ comparison: ScanComparison?) -> some View {
    if let comparison {
      if comparison.grew.isEmpty, comparison.shrank.isEmpty {
        ContentUnavailableView(.compareHeadlineUnchanged, systemImage: "equal.circle")
      } else {
        List {
          section(String(localized: .compareSectionGrew), comparison.grew, total: comparison.grownBytes)
          section(String(localized: .compareSectionShrank), comparison.shrank, total: comparison.shrunkBytes)
        }
      }
    } else {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder
  private func section(_ title: String, _ changes: [FolderChange], total: Int64) -> some View {
    if !changes.isEmpty {
      Section {
        ForEach(changes) { ChangeRow(change: $0) }
      } header: {
        HStack {
          Text(title)
          Spacer()
          Text(ChangeRow.signed(total))
        }
      }
    }
  }

  private func day(_ scan: ScanSnapshot) -> String {
    scan.finishedAt.formatted(.dateTime.month(.wide).day())
  }
}

struct ChangeRow: View {
  let change: FolderChange

  var body: some View {
    HStack {
      VStack(alignment: .leading) {
        Text(change.path.last ?? "")
        Text(.compareRowSizes(before: size(change.bytesBefore), after: size(change.bytesAfter))).detailStyle()
      }
      Spacer()
      Text(Self.signed(change.delta)).bold().monospacedDigit()
    }
    .help("~/" + change.path.joined(separator: "/"))
  }

  static func signed(_ bytes: Int64) -> String {
    (bytes < 0 ? "−" : "+") + abs(bytes).formatted(.byteCount(style: .file))
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }
}
