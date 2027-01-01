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
      alert.messageText = UpdateText.consentTitle
      alert.informativeText = UpdateText.consentMessage
      alert.addButton(withTitle: UpdateText.consentYes)
      alert.addButton(withTitle: UpdateText.consentNo)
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
    alert.messageText = UpdateText.failedTitle
    alert.informativeText = UpdateText.failedMessage
    alert.runModal()
  }
}

/// Vassoura > Check for Updates…, under "About".
struct DirectUpdateCommands: Commands {
  var body: some Commands {
    CommandGroup(after: .appInfo) {
      Button(UpdateText.menuCheck) {
        DirectUpdates.checkByHand()
      }
    }
  }
}

/// The "Updates" tab in Settings.
struct DirectUpdateSettingsView: View {
  @State private var automatic = DirectUpdates.updater.automaticallyChecksForUpdates

  var body: some View {
    Form {
      Section {
        LabeledContent(UpdateText.settingsVersion) {
          Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        }
        LabeledContent(UpdateText.settingsLastChecked) {
          if let date = DirectUpdates.updater.lastUpdateCheckDate {
            Text(date, style: .date)
          } else {
            Text(UpdateText.settingsNever)
          }
        }
        Button(UpdateText.settingsCheckNow) {
          DirectUpdates.checkByHand()
        }
      }
      Section {
        Toggle(UpdateText.settingsAutomatic, isOn: Binding(
          get: { automatic },
          set: { value in
            automatic = value
            DirectUpdates.updater.automaticallyChecksForUpdates = value
            if value { DirectUpdates.startIfNeeded() }
          }
        ))
      }
    }
    .formStyle(.grouped)
  }
}
#endif
