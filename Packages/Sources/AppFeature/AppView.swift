import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct AppView: View {
  @Bindable var store: StoreOf<AppFeature>
  @Environment(\.scenePhase) private var scenePhase

  public init(store: StoreOf<AppFeature>) {
    self.store = store
  }

  public var body: some View {
    VStack(spacing: 0) {
      if store.isLimitedMode {
        LimitedModeBanner {
          store.send(.openDiskAccessSettingsTapped)
        }
        Divider()
      }
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(minWidth: 720, minHeight: 480)
    .toolbar {
      ToolbarItem(placement: .principal) {
        Picker("Section", selection: $store.section.sending(\.sectionSelected)) {
          ForEach(AppFeature.Section.allCases) { section in
            Text(section.title).tag(section)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
      }
    }
    .tint(Palette.accent)
    .task { store.send(.onAppear) }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { store.send(.becameActive) }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch store.section {
    case .folders:
      ContentUnavailableView(
        "No scan yet",
        systemImage: "folder",
        description: Text("The folder list arrives in the first release.")
      )
    case .sweep:
      ContentUnavailableView(
        "Nothing to sweep yet",
        systemImage: "sparkles",
        description: Text("Suggestions appear here after a scan.")
      )
    case .history:
      ContentUnavailableView(
        "No history yet",
        systemImage: "clock.arrow.circlepath",
        description: Text("Every cleanup is recorded here.")
      )
    }
  }
}

/// Explains limited mode and opens the right pane in System Settings.
struct LimitedModeBanner: View {
  let openSettings: () -> Void

  var body: some View {
    HStack(spacing: Spacing.medium) {
      Image(systemName: "lock.shield")
        .font(.title2)
        .foregroundStyle(Palette.review)
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text("Vassoura can't see the whole disk yet")
          .font(Typography.rowTitle)
        Text(
          """
          Without Full Disk Access some folders are skipped and their sizes are missing. \
          Nothing is ever removed without your review.
          """
        )
          .font(Typography.rowDetail)
          .foregroundStyle(Palette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: Spacing.large)
      Button("Open System Settings", action: openSettings)
    }
    .padding(Spacing.large)
  }
}

#Preview("Limited mode") {
  AppView(
    store: Store(initialState: AppFeature.State(diskAccess: .limited)) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .limited }
      $0.diskAccess.openSettings = {}
    }
  )
}

#Preview("Full access") {
  AppView(
    store: Store(initialState: AppFeature.State(diskAccess: .granted)) {
      AppFeature()
    }
  )
}
