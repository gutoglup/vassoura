// Copied by scripts/pr-report.sh into a temporary checkout of a pull request, next to the scenes.
import AppKit
import Foundation
import SwiftUI
import Testing

@MainActor
enum PRSnapshot {
  /// Draws a view in light and dark mode. The report orders the scenes by name and makes a title of it:
  /// `1-ordered-by-size` becomes "Ordered by size". Use lower case letters, digits and hyphens.
  static func draw(
    _ scene: String, width: CGFloat = 900, height: CGFloat = 560, @ViewBuilder _ view: () -> some View
  ) async throws {
    let output = try #require(ProcessInfo.processInfo.environment["SNAPSHOT_DIR"])
    try #require(scene.wholeMatch(of: /[a-z0-9-]+/) != nil)
    let size = NSRect(x: 0, y: 0, width: width, height: height)
    for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      let window = NSWindow(contentRect: size, styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = NSAppearance(named: appearance)
      let host = NSHostingView(
        rootView: view()
          .frame(width: width, height: height)
          .background(Color(nsColor: .windowBackgroundColor))
      )
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .seconds(1))
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try #require(bitmap.representation(using: .png, properties: [:]))
        .write(to: URL(filePath: "\(output)/\(scene)-\(mode).png"))
      window.close()
    }
  }
}
