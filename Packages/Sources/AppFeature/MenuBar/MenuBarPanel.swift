import DesignSystem
import SwiftUI

/// What the menu bar item opens. It takes plain values, so it can be previewed.
struct MenuBarPanel: View {
  var freeBytes: Int64?
  var limitGB: Int
  var isLow: Bool
  var scannedAt: Date?
  var isScanning: Bool
  var sweepableBytes: Int64?
  var nextCleanup: Date?
  var open: () -> Void = {}
  var settings: () -> Void = {}
  var quit: () -> Void = {}

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text(freeBytes.map { String(localized: """
          \($0.formatted(.byteCount(style: .file))) free
          """) } ?? String(localized: """
          Free space unknown
          """))
          .font(Typography.headline)
        Text(scanned)
          .detailStyle()
      }
      if isLow {
        Label("Below your \(limitGB) GB limit", systemImage: "exclamationmark.circle.fill")
          .font(Typography.rowTitle)
          .foregroundStyle(Palette.review)
      }
      if scannedAt != nil {
        HStack {
          Text("Can be swept")
          Spacer()
          Text(sweepableBytes?.formatted(.byteCount(style: .file)) ?? String(localized: "Looking…"))
            .font(Typography.size)
        }
        .accessibilityElement(children: .combine)
      }
      Text(cleanup)
        .detailStyle()
      Divider()
      item(String(localized: "Open Vassoura"), action: open)
      item(String(localized: "Settings…"), shortcut: "⌘,", action: settings)
        .keyboardShortcut(",")
      Divider()
      item(String(localized: "Quit Vassoura"), shortcut: "⌘Q", action: quit)
        .keyboardShortcut("q")
    }
    .padding(Spacing.large)
    .frame(width: 320)
  }

  private var cleanup: String {
    guard let nextCleanup else { return String(localized: "Automatic cleanup is off") }
    let when = nextCleanup.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    return String(localized: "Next cleanup: \(when)")
  }

  private var scanned: String {
    if isScanning { return String(localized: "Scanning…") }
    guard let scannedAt else { return String(localized: "Not scanned yet") }
    return String(localized: "Scanned \(scannedAt.formatted(RelativeDate.style))")
  }

  private func item(_ title: String, shortcut: String = "", action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack {
        Text(title)
        Spacer()
        Text(shortcut)
          .foregroundStyle(Palette.secondaryText)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
