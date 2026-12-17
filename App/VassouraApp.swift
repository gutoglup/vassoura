import AppFeature
import SwiftUI

@main
struct VassouraApp: App {
  var body: some Scene {
    Window("Vassoura", id: "main") {
      RootView()
    }
    .windowToolbarStyle(.unified)
  }
}
