#if DIRECT
import AppKit
import SwiftUI
import UpdateKit

/// Updates of the direct download. The App Store build is compiled without `DIRECT`, so it
/// contains no Sparkle and none of this.
@MainActor
enum DirectUpdates {
  static let updater = SparkleUpdater()

  private static let askedKey = "updates.consentAsked"
  private static var started = false

  /// Asks once, on the first launch, whether to check automatically. Nothing is contacted before the answer.
  static func launch() {
    let defaults = UserDefaults.standard
    if !defaults.bool(forKey: askedKey) {
      defaults.set(true, forKey: askedKey)
      let alert = NSAlert()
      alert.messageText = String(localized: "updates.consent.title")
      alert.informativeText = String(localized: "updates.consent.message")
      alert.addButton(withTitle: String(localized: "updates.consent.yes"))
      alert.addButton(withTitle: String(localized: "updates.consent.no"))
      let agreed = alert.runModal() == .alertFirstButtonReturn
      updater.automaticallyChecksForUpdates = agreed
    }
    if updater.automaticallyChecksForUpdates {
      startIfNeeded()
    }
  }

  /// Starts Sparkle the first time it is needed: at launch after consent, or on the person's request.
  static func startIfNeeded() {
    guard !started else { return }
    do {
      try updater.start()
      started = true
    } catch {
      showFailure()
    }
  }

  /// "Check for Updates…": the person asked, so the check runs even when automatic checks are off.
  static func checkByHand() {
    startIfNeeded()
    updater.checkForUpdates()
  }

  static func showFailure() {
    let alert = NSAlert()
    alert.messageText = String(localized: "updates.failed.title")
    alert.informativeText = String(localized: "updates.failed.message")
    alert.runModal()
  }
}

/// Vassoura > Check for Updates…, under "About".
struct DirectUpdateCommands: Commands {
  var body: some Commands {
    CommandGroup(after: .appInfo) {
      Button(String(localized: "updates.menu.check")) {
        DirectUpdates.checkByHand()
      }
    }
  }
}

/// The "Updates" group in Settings > General.
struct DirectUpdateSettingsSection: View {
  @State private var automatic = DirectUpdates.updater.automaticallyChecksForUpdates

  var body: some View {
    Section(String(localized: "updates.settings.title")) {
      Toggle(String(localized: "updates.settings.automatic"), isOn: Binding(
        get: { automatic },
        set: { value in
          automatic = value
          DirectUpdates.updater.automaticallyChecksForUpdates = value
          if value { DirectUpdates.startIfNeeded() }
        }
      ))
      LabeledContent(String(localized: "updates.settings.version")) {
        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
      }
      LabeledContent(String(localized: "updates.settings.lastChecked")) {
        if let date = DirectUpdates.updater.lastUpdateCheckDate {
          Text(date, style: .date)
        } else {
          Text(String(localized: "updates.settings.never"))
        }
      }
      Button(String(localized: "updates.settings.checkNow")) {
        DirectUpdates.checkByHand()
      }
    }
  }
}
#endif
