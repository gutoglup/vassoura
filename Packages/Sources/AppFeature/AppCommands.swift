import ComposableArchitecture
import SwiftUI

/// The menu bar commands of the main window. They only look: none of them
/// removes anything.
public struct AppCommands: Commands {
  public init() {}

  public var body: some Commands {
    // Ahead of "Show Toolbar", in the View menu.
    CommandGroup(before: .toolbar) {
      ViewMenuItems()
    }
  }
}

/// A view of its own, so that it follows the changes of the store.
private struct ViewMenuItems: View {
  /// Missing while another window, or none, is in front.
  @FocusedValue(\.appStore) private var store

  var body: some View {
    ForEach(AppFeature.Section.allCases) { section in
      // A toggle, so that the menu marks the section on screen.
      Toggle(
        section.title,
        isOn: Binding(get: { store?.section == section }, set: { _ in store?.send(.sectionSelected(section)) })
      )
      .keyboardShortcut(section.shortcut)
      .disabled(store?.canSwitchSection != true)
    }
    Divider()
    Button(.foldersScanAgainButton) { store?.send(.scanButtonTapped) }
      .keyboardShortcut("r")
      .disabled(store?.canScanAgain != true)
    Divider()
  }
}

extension AppFeature.Section {
  /// With Command, in the order of the picker.
  var shortcut: KeyEquivalent {
    switch self {
    case .folders: "1"
    case .sweep: "2"
    case .history: "3"
    }
  }
}

extension FocusedValues {
  /// The store of the main window, while it is in front.
  @Entry var appStore: StoreOf<AppFeature>?
}
