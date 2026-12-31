import AppFeature
import AppIntents

/// The ready-made shortcuts of the actions in `AppFeature`. They are here because Xcode leaves
/// the ones of a package out of the app. The phrases are the keys of `AppShortcuts.xcstrings`.
struct VassouraShortcuts: AppShortcutsProvider {
  static let shortcutTileColor: ShortcutTileColor = .blue

  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: GetFreeSpaceIntent(),
      phrases: ["How much free space is on \(.applicationName)?"],
      shortTitle: "shortcuts.action.freeSpace",
      systemImageName: "internaldrive"
    )
    AppShortcut(
      intent: GetSweepableIntent(),
      phrases: ["What can \(.applicationName) sweep?"],
      shortTitle: "shortcuts.action.sweepable",
      systemImageName: "broom"
    )
    AppShortcut(
      intent: ScanAgainIntent(),
      phrases: ["Scan again with \(.applicationName)"],
      shortTitle: "shortcuts.action.scan",
      systemImageName: "arrow.clockwise"
    )
    AppShortcut(
      intent: OpenSweepIntent(),
      phrases: ["Open Sweep in \(.applicationName)"],
      shortTitle: "shortcuts.action.openSweep",
      systemImageName: "sparkles"
    )
  }
}
