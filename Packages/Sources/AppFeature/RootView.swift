import ComposableArchitecture
import SwiftUI

/// The app's entry view. It owns the single store for the main window, so
/// the app target only needs to import this module.
public struct RootView: View {
  @State private var store = Store(initialState: AppFeature.State()) {
    AppFeature()
  }

  public init() {}

  public var body: some View {
    AppView(store: store)
  }
}
