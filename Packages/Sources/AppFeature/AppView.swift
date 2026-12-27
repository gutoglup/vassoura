import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct AppView: View {
  @Bindable var store: StoreOf<AppFeature>
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openWindow) private var openWindow

  public init(store: StoreOf<AppFeature>) {
    self.store = store
  }

  public var body: some View {
    VStack(spacing: 0) {
      if store.isLimitedMode {
        LimitedModeBanner(
          openSettings: { store.send(.openDiskAccessSettingsTapped) },
          showGuide: { store.send(.accessGuideTapped) }
        )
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
      ToolbarItem(placement: .primaryAction) {
        Button("Disks", systemImage: "externaldrive") { openWindow(id: DisksRootView.windowID) }
          .help("Other disks connected to this Mac")
      }
    }
    .sheet(item: $store.scope(state: \.folderAccess, action: \.folderAccess)) { access in
      FolderAccessView(store: access)
    }
    .sheet(item: $store.scope(state: \.aiSetup, action: \.aiSetup)) { setup in
      AISetupView(store: setup) { store.send(.aiSetup(.dismiss)) }
    }
    .sheet(
      isPresented: Binding(
        get: { store.isShowingAccessGuide },
        set: { if !$0 { store.send(.accessGuideDismissed) } }
      )
    ) {
      AccessGuideView(
        notNow: { store.send(.accessGuideDismissed) },
        openSettings: { store.send(.openDiskAccessSettingsTapped) }
      )
    }
    .task { store.send(.onAppear) }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { store.send(.becameActive) }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch store.section {
    case .folders:
      FoldersView(store: store)
    case .sweep:
      SweepView(store: store)
    case .history:
      HistoryView(store: store.scope(state: \.history, action: \.history))
    }
  }
}

/// Explains limited mode and opens the right pane in System Settings.
struct LimitedModeBanner: View {
  let openSettings: () -> Void
  let showGuide: () -> Void

  var body: some View {
    NoticeRow(
      title: String(localized: "Vassoura can't see the whole disk yet"),
      message: String(localized: """
        Without Full Disk Access some folders are skipped and their sizes are missing. \
        Nothing is ever removed without your review.
        """),
      systemImage: "lock.shield",
      link: NoticeLink(title: String(localized: "How to turn on access"), action: showGuide)
    ) {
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
