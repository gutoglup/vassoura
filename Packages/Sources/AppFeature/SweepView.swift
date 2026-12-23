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
      .onChange(of: store.lastScan?.finishedAt, initial: true) { sweep.send(.scanChanged) }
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
        Label("Nothing to sweep yet", systemImage: "sparkles")
      } description: {
        Text(store.isScanning ? "Scanning…" : "Suggestions appear here after a scan.")
      } actions: {
        if !store.isScanning { Button("Scan Home Folder") { store.send(.scanButtonTapped) } }
      }
    } else if sweep.items.isEmpty, sweep.isSearching {
      ProgressView("Looking for what can be swept…")
    } else if sweep.items.isEmpty {
      ContentUnavailableView {
        Label("Nothing to sweep", systemImage: "sparkles")
      } description: {
        Text("The last scan found nothing to suggest. Other folders are still in Folders.")
      } actions: {
        Button("Scan Again") { store.send(.scanButtonTapped) }
          .disabled(store.isScanning)
      }
    } else {
      SweepListView(store: sweep)
    }
  }
}

private struct SweepListView: View {
  let store: StoreOf<SweepFeature>

  var body: some View {
    let selected = store.selected
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text("\(itemCount(selected.count)) selected · \(size(selected.total))")
          .font(Typography.headline)
        Text("Safe items start selected. Anything marked Review waits for you.")
          .font(Typography.rowDetail)
          .foregroundStyle(Palette.secondaryText)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.large)
      Divider()
      List {
        ForEach(store.groups) { group in
          Section {
            ForEach(group.items) { item in
              SweepRow(store: store, item: item)
            }
          } header: {
            header(group)
          }
        }
      }
      Divider()
      HStack {
        Text(
          store.isSearching
            ? "Still looking at your projects…" : "Nothing is removed until you confirm the review."
        )
        .font(Typography.rowDetail)
        .foregroundStyle(Palette.secondaryText)
        Spacer()
        Button("Simulate") { store.send(.simulateTapped) }
        Button("Review \(itemCount(selected.count))…") { store.send(.reviewTapped) }
          .buttonStyle(.borderedProminent)
      }
      .disabled(selected.isEmpty)
      .padding(Spacing.large)
    }
  }

  private func header(_ group: SweepFeature.Group) -> some View {
    let available = group.items.filter { store.blocked[$0.path] == nil }
    let count = group.items.filter(store.state.isSelected).count
    return HStack(spacing: Spacing.small) {
      // Shows the mixed state when only some are selected.
      Toggle(
        sources: available.map { item in
          Binding(get: { store.state.isSelected(item) }, set: { store.send(.groupToggled(group.id, $0)) })
        },
        isOn: \.self
      ) {
        Text("Select all in \(group.title)")
      }
      .toggleStyle(.checkbox)
      .labelsHidden()
      .disabled(available.isEmpty)
      Text(group.title)
        .font(Typography.rowTitle)
        .foregroundStyle(Palette.primaryText)
      Text("\(group.subtitle) · \(count) of \(group.items.count) selected")
        .font(Typography.rowDetail)
        .foregroundStyle(Palette.secondaryText)
      Spacer()
      Text(size(group.sizeInBytes))
        .font(Typography.size)
        .foregroundStyle(Palette.primaryText)
    }
  }
}

private struct SweepRow: View {
  let store: StoreOf<SweepFeature>
  let item: SweepFeature.Item

  var body: some View {
    let app = store.blocked[item.path]
    let method = store.state.method(of: item)
    HStack(spacing: Spacing.medium) {
      Toggle(
        item.name,
        isOn: Binding(get: { store.state.isSelected(item) }, set: { store.send(.itemToggled(item.path, $0)) })
      )
      .toggleStyle(.checkbox)
      .labelsHidden()
      .disabled(app != nil)
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text(item.name)
          .font(Typography.rowTitle)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(item.url.path(percentEncoded: false))
        Group {
          if let app {
            Label(CleanRefusal.appRunning(app).message, systemImage: "pause.circle")
          } else {
            Text(explanation(method))
          }
        }
        .font(Typography.rowDetail)
        .foregroundStyle(Palette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
        if method == .deletePermanently {
          Label("Skips the Trash. This can't be undone.", systemImage: "exclamationmark.triangle")
            .font(Typography.rowDetail)
            .foregroundStyle(.red)
        }
      }
      Spacer(minLength: Spacing.large)
      StatusBadge(item.verdict.status == .canSweep ? .canSweep : .review)
        .fixedSize()
        .frame(width: 100, alignment: .leading)
      Group {
        if app != nil {
          Button("Try Again") { store.send(.retryBlockedTapped(item.path)) }
        } else {
          Picker(
            "Method for \(item.name)",
            selection: Binding(get: { method }, set: { store.send(.methodChosen(item.path, $0)) })
          ) {
            ForEach(item.methods, id: \.self) { Text($0.title).tag($0) }
          }
          .labelsHidden()
        }
      }
      .frame(width: 170)
      Text(size(item.sizeInBytes))
        .font(Typography.size)
        .frame(width: 80, alignment: .trailing)
    }
    .padding(.vertical, Spacing.xSmall)
    .padding(.leading, Spacing.large)
  }

  private func explanation(_ method: CleanMethod) -> String {
    if let lastActive = item.project?.lastActive {
      return "Project last active \(lastActive.formatted(RelativeDate.style)), nothing uncommitted."
    }
    guard method == .officialCommand, let command = item.command else { return item.verdict.explanation }
    return "\(item.verdict.explanation) Runs \(command.line)."
  }
}

extension CleanMethod {
  var title: String {
    switch self {
    case .trash: "Move to Trash"
    case .officialCommand: "Official Command"
    case .deletePermanently: "Delete Permanently"
    }
  }
}

extension [SweepFeature.Planned] {
  var total: Int64 { reduce(0) { $0 + $1.item.sizeInBytes } }

  func using(_ method: CleanMethod) -> Self { filter { $0.method == method } }
}

func size(_ bytes: Int64) -> String {
  bytes.formatted(.byteCount(style: .file))
}

func itemCount(_ count: Int) -> String {
  count == 1 ? "1 item" : "\(count) items"
}
