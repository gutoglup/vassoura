import AppKit
import ComposableArchitecture
import SwiftUI

/// The stores shared by the window and the menu bar item, so both say the same.
@MainActor
enum Stores {
  static let app = Store(initialState: AppFeature.State()) {
    AppFeature()
  }
  static let menuBar = Store(initialState: MenuBarFeature.State()) {
    MenuBarFeature()
  }
}

/// The item in the menu bar.
public struct MenuBarLabel: View {
  private let store = Stores.menuBar

  public init() {}

  public var body: some View {
    Image(nsImage: MenuBarIcon.image(free: store.shortFree, isLow: store.isLow))
      .task { store.send(.task) }
  }
}

/// The panel of the menu bar item. The app target only needs to put it in a
/// `MenuBarExtra` scene, with the id of the main window.
public struct MenuBarRootView: View {
  private let app = Stores.app
  private let menuBar = Stores.menuBar
  private let mainWindowID: String
  @Environment(\.openWindow) private var openWindow
  @Environment(\.openSettings) private var openSettings

  public init(mainWindowID: String) {
    self.mainWindowID = mainWindowID
  }

  public var body: some View {
    let sweep = app.sweep
    MenuBarPanel(
      freeBytes: menuBar.freeBytes,
      limitGB: menuBar.limitGB,
      isLow: menuBar.isLow,
      scannedAt: app.lastScan?.finishedAt,
      isScanning: app.isScanning,
      sweepableBytes: sweep.isSearching
        ? nil
        : sweep.items.filter { $0.verdict.status == .canSweep }.reduce(0) { $0 + $1.sizeInBytes },
      nextCleanup: menuBar.nextCleanup,
      open: {
        openWindow(id: mainWindowID)
        NSApp.activate()
      },
      settings: {
        openSettings()
        NSApp.activate()
      },
      quit: { NSApp.terminate(nil) }
    )
    .onAppear {
      menuBar.send(.refresh)
      app.send(.onAppear)
    }
    // The window may be closed, so the panel asks for the suggestions itself.
    .onChange(of: app.lastScan?.finishedAt, initial: true) { app.send(.sweep(.scanChanged)) }
  }
}
