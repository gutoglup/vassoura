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

  private func message(_ activity: AppFeature.SweepActivity) -> String {
    switch activity {
    case .scanning: String(localized: "Scanning… macOS may ask for access to some folders.")
    case .searching: String(localized: "Looking at your projects… macOS may ask for access to a folder.")
    }
  }

  @ViewBuilder
  private var suggestions: some View {
    if store.lastScan == nil, store.isScanning {
      FirstScanView(folders: store.progress?.foldersScanned ?? 0) {
        store.send(.cancelScanTapped)
      }
    } else if store.lastScan == nil {
      ContentUnavailableView {
        BroomLabel(Text("Nothing to sweep yet"))
      } description: {
        Text("Suggestions appear here after a scan.")
      } actions: {
        Button("Scan Home Folder") { store.send(.scanButtonTapped) }.primaryButton()
      }
    } else if sweep.items.isEmpty, sweep.commandOnly.isEmpty, let activity = store.sweepActivity {
      ProgressView {
        Text(message(activity))
      }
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
      VStack(spacing: 0) {
        if let activity = store.sweepActivity {
          HStack(spacing: Spacing.small) {
            ProgressView().controlSize(.small)
            Text(message(activity)).detailStyle()
            Spacer()
          }
          .padding(.horizontal, Spacing.large)
          .padding(.vertical, Spacing.small)
          .accessibilityElement(children: .combine)
          Divider()
        }
        SweepListView(store: sweep)
      }
    }
  }
}
