import ComposableArchitecture
import SwiftUI

/// The app's entry view. Its store is shared with the menu bar item, so the
/// app target only needs to import this module.
public struct RootView: View {
  private let store = Stores.app

  public init() {}

  public var body: some View {
    AppView(store: store)
      .onOpenURL { store.send(.openedURL($0)) }
  }
}
