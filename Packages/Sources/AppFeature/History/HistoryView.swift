import ComposableArchitecture
import DesignSystem
import ScanKit
import SwiftUI

/// The History section: the timeline, or the comparison of two scans.
struct HistoryView: View {
  let store: StoreOf<HistoryFeature>

  var body: some View {
    content
      .task { store.send(.appeared) }
      .sheet(isPresented: Binding(
        get: { store.export != nil },
        set: { if !$0 { store.send(.exportCancelled) } }
      )) {
        ExportReportView(store: store)
      }
  }

  @ViewBuilder
  private var content: some View {
    if !store.isLoaded {
      ProgressView()
    } else if store.compare != nil {
      CompareView(store: store)
    } else if store.entries.isEmpty {
      empty
    } else {
      timeline
    }
  }

  private var empty: some View {
    ContentUnavailableView {
      if store.readFailed {
        Label(.historyErrorTitle, systemImage: "clock.arrow.circlepath")
      } else {
        BroomLabel(Text(.historyEmptyTitle))
      }
    } description: {
      Text(
        store.readFailed
          ? .historyErrorDetail
          : .historyEmptyDetail
      )
    } actions: {
      Button(.historyEmptyScanButton) { store.send(.scanTapped) }
        .primaryButton()
    }
  }

  private var timeline: some View {
    VStack(spacing: 0) {
      HStack {
        Heading(String(localized: .historyHeaderTitle), subtitle: summary)
        Spacer()
        Button(.historyExportButton) { store.send(.exportTapped) }
        Button(.historyCompareButton) { store.send(.compareTapped) }
          .primaryButton()
          .disabled(!store.canCompare)
      }
      .padding(Spacing.large)
      Divider()
      if store.readFailed {
        Text(.historyPartialDetail)
          .detailStyle()
          .padding(Spacing.medium)
      }
      List {
        ForEach(days, id: \.day) { group in
          Section(group.day.formatted(.dateTime.month(.wide).day())) {
            ForEach(group.entries) { entry in
              HistoryRow(store: store, entry: entry)
            }
          }
        }
      }
    }
  }

  private var days: [(day: Date, entries: [HistoryEntry])] {
    Dictionary(grouping: store.entries) { Calendar.current.startOfDay(for: $0.date) }
      .sorted { $0.key > $1.key }
      .map { (day: $0.key, entries: $0.value) }
  }

  private var summary: String {
    let scans = store.scans.count
    let cleanups = store.entries.count - scans
    let since = store.entries.last.map { $0.date.formatted(.dateTime.month(.wide).day()) } ?? ""
    let scanned = String(localized: .historyHeaderScansCount(count: scans))
    let cleaned = String(localized: .historyHeaderCleanupsCount(count: cleanups))
    return String(localized: .historyHeaderSummary(scans: scanned, cleanups: cleaned, date: since))
  }
}
