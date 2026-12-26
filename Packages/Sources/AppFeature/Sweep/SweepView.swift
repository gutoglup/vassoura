import CleanKit
import ComposableArchitecture
import DesignSystem
import RulesKit
import SwiftUI

/// The only screen that leads to removing files: suggestions, simulation,
/// final review, progress and result.
struct SweepView: View {
  let store: StoreOf<AppFeature>
  @Environment(\.scenePhase) private var scenePhase

  private var sweep: StoreOf<SweepFeature> {
    store.scope(state: \.sweep, action: \.sweep)
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onChange(of: store.lastScan?.updatedAt, initial: true) { sweep.send(.scanChanged) }
      .onAppear { sweep.send(.appeared) }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { sweep.send(.appeared) }
      }
      .sheet(
        isPresented: Binding(
          get: { sweep.review != nil },
          set: { if !$0 { sweep.send(.reviewCancelled) } }
        )
      ) {
        SweepReviewSheet(store: sweep)
      }
  }

  @ViewBuilder
  private var content: some View {
    switch sweep.phase {
    case .list:
      suggestions
    case .simulation:
      SweepSimulationView(store: sweep)
    case let .cleaning(run):
      SweepCleaningView(store: sweep, run: run)
    case let .result(run):
      SweepResultView(store: sweep, run: run)
    }
  }

  @ViewBuilder
  private var suggestions: some View {
    if store.lastScan == nil {
      ContentUnavailableView {
        BroomLabel(Text("Nothing to sweep yet"))
      } description: {
        Text(store.isScanning ? "Scanning…" : "Suggestions appear here after a scan.")
      } actions: {
        if !store.isScanning { Button("Scan Home Folder") { store.send(.scanButtonTapped) }.primaryButton() }
      }
    } else if sweep.items.isEmpty, sweep.commandOnly.isEmpty, sweep.isSearching {
      ProgressView("Looking for what can be swept…")
    } else if sweep.items.isEmpty, sweep.commandOnly.isEmpty {
      ContentUnavailableView {
        BroomLabel(Text("Nothing to sweep"))
      } description: {
        Text("The last scan found nothing to suggest. Other folders are still in Folders.")
      } actions: {
        Button("Scan Again") { store.send(.scanButtonTapped) }
          .disabled(store.isScanning)
          .primaryButton()
      }
    } else {
      SweepListView(store: sweep)
    }
  }
}
