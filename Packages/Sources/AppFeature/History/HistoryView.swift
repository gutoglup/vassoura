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
        Label("The history can't be read", systemImage: "clock.arrow.circlepath")
      } else {
        BroomLabel(Text("No history yet"))
      }
    } description: {
      Text(
        store.readFailed
          ? "The files were left as they are."
          : "Every scan and cleanup is recorded here, so you can see what grew and what was removed."
      )
    } actions: {
      Button("Scan Home Folder") { store.send(.scanTapped) }
        .buttonStyle(.borderedProminent)
    }
  }

  private var timeline: some View {
    VStack(spacing: 0) {
      HStack {
        Heading(String(localized: "History"), subtitle: summary)
        Spacer()
        Button("Export Report…") { store.send(.exportTapped) }
        Button("Compare Scans") { store.send(.compareTapped) }
          .buttonStyle(.borderedProminent)
          .disabled(!store.canCompare)
      }
      .padding(Spacing.large)
      Divider()
      if store.readFailed {
        Text("Part of the history can't be read, so this list is incomplete.")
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
    let scanned = scans == 1 ? String(localized: "1 scan") : String(localized: "\(scans) scans")
    let cleaned = cleanups == 1 ? String(localized: "1 cleanup") : String(localized: "\(cleanups) cleanups")
    return String(localized: "\(scanned) and \(cleaned) since \(since)")
  }
}
