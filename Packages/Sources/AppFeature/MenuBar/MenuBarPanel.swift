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

  private var sweepable: String {
    sweepableBytes?.formatted(.byteCount(style: .file)) ?? String(localized: .menuBarPanelSweepableSearching)
  }

  private var free: String {
    guard let freeBytes else { return String(localized: .menuBarPanelFreeUnknown) }
    return String(localized: .menuBarIconFree(size: freeBytes.formatted(.byteCount(style: .file))))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text(free)
          .font(Typography.headline)
        Text(scanned)
          .detailStyle()
      }
      if isLow {
        Label(.menuBarPanelFreeBelowLimit(limit: limitGB), systemImage: "exclamationmark.circle.fill")
          .font(Typography.rowTitle)
          .foregroundStyle(Palette.review)
      }
      if scannedAt != nil {
        HStack {
          Text(.menuBarPanelSweepableLabel)
          Spacer()
          Text(sweepable)
            .font(Typography.size)
        }
        .accessibilityElement(children: .combine)
      }
      Text(cleanup)
        .detailStyle()
      Divider()
      item(String(localized: .menuBarPanelOpenButton), action: open)
      item(String(localized: .menuBarPanelSettingsButton), shortcut: "⌘,", action: settings)
        .keyboardShortcut(",")
      Divider()
      item(String(localized: .menuBarPanelQuitButton), shortcut: "⌘Q", action: quit)
        .keyboardShortcut("q")
    }
    .padding(Spacing.large)
    .frame(width: 320)
  }

  private var cleanup: String {
    guard let nextCleanup else { return String(localized: .menuBarPanelAutomationOff) }
    let when = nextCleanup.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    return String(localized: .menuBarPanelAutomationNext(date: when))
  }

  private var scanned: String {
    if isScanning { return String(localized: .menuBarPanelScanInProgress) }
    guard let scannedAt else { return String(localized: .menuBarPanelScanNever) }
    return String(localized: .menuBarPanelScanDate(date: scannedAt.formatted(RelativeDate.style)))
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
