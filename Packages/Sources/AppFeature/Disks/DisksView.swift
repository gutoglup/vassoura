import ComposableArchitecture
import DesignSystem
import ScanKit
import SwiftUI

/// The "Disks" window.
public struct DisksRootView: View {
  public static let windowID = "disks"

  @State private var store = Store(initialState: DisksFeature.State()) {
    DisksFeature()
  }
  @Environment(\.scenePhase) private var scenePhase

  public init() {}

  public var body: some View {
    DisksView(store: store)
      .frame(minWidth: 640, minHeight: 460)
      .tint(Palette.accent)
      .onAppear { store.send(.refresh) }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { store.send(.refresh) }
      }
  }
}

struct DisksView: View {
  let store: StoreOf<DisksFeature>

  var body: some View {
    NavigationSplitView {
      List(selection: Binding(get: { store.selected }, set: { store.send(.volumeSelected($0)) })) {
        ForEach(store.volumes) { volume in
          VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Label(volume.name, systemImage: "externaldrive")
            Text("\(size(volume.freeBytes)) free of \(size(volume.totalBytes))").detailStyle()
          }
          .tag(volume.url)
        }
      }
      .navigationSplitViewColumnWidth(min: 200, ideal: 220)
      .toolbar {
        Button("Check Again", systemImage: "arrow.clockwise") { store.send(.refresh) }
      }
    } detail: {
      detail
    }
  }

  @ViewBuilder private var detail: some View {
    if store.volumes.isEmpty {
      ContentUnavailableView(
        "No other disk connected", systemImage: "externaldrive",
        description: Text("The startup disk is in the main window.")
      )
    } else if store.isScanning {
      VStack(spacing: Spacing.large) {
        ProgressView()
        Text("\(store.progress?.foldersScanned ?? 0) folders, \(size(store.progress?.bytesFound ?? 0))")
          .monospacedDigit()
        Button("Cancel") { store.send(.cancelTapped) }
      }
    } else if store.failed {
      ContentUnavailableView("The disk couldn't be read", systemImage: "exclamationmark.triangle")
    } else if let listing = store.listing {
      list(listing)
    } else {
      ContentUnavailableView("Choose a disk to scan it", systemImage: "externaldrive")
    }
  }

  private func list(_ listing: DisksFeature.Listing) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text("\(size(listing.totalBytes)) in use").font(.title2.bold())
        if listing.unreadableCount > 0 {
          Text("\(listing.unreadableCount) folders couldn't be read, so sizes are incomplete.").detailStyle()
        }
        Text("Vassoura only reads other disks. Remove files in the Finder.").detailStyle()
      }
      .padding(Spacing.large)
      List(listing.folders, children: \.children) { folder in
        HStack {
          Label(folder.url.lastPathComponent, systemImage: "folder")
          Spacer()
          Text(size(folder.bytes)).monospacedDigit()
        }
        .contextMenu {
          Button("Show in Finder") { store.send(.showInFinderTapped(folder.url)) }
        }
      }
    }
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }
}
