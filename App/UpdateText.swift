import Foundation

/// The texts of the updates. Not behind `DIRECT`: the string catalog check reads the keys of
/// every build, and the App Store build shows none of them.
enum UpdateText {
  /// Text of `updates.menu.check`.
  static var menuCheck: String { String(localized: "updates.menu.check") }
  /// Text of `updates.consent.title`.
  static var consentTitle: String { String(localized: "updates.consent.title") }
  /// Text of `updates.consent.message`.
  static var consentMessage: String { String(localized: "updates.consent.message") }
  /// Text of `updates.consent.yes`.
  static var consentYes: String { String(localized: "updates.consent.yes") }
  /// Text of `updates.consent.no`.
  static var consentNo: String { String(localized: "updates.consent.no") }
  /// Text of `updates.failed.title`.
  static var failedTitle: String { String(localized: "updates.failed.title") }
  /// Text of `updates.failed.message`.
  static var failedMessage: String { String(localized: "updates.failed.message") }
  /// Text of `updates.settings.title`.
  static var settingsTitle: String { String(localized: "updates.settings.title") }
  /// Text of `updates.settings.automatic`.
  static var settingsAutomatic: String { String(localized: "updates.settings.automatic") }
  /// Text of `updates.settings.version`.
  static var settingsVersion: String { String(localized: "updates.settings.version") }
  /// Text of `updates.settings.lastChecked`.
  static var settingsLastChecked: String { String(localized: "updates.settings.lastChecked") }
  /// Text of `updates.settings.never`.
  static var settingsNever: String { String(localized: "updates.settings.never") }
  /// Text of `updates.settings.checkNow`.
  static var settingsCheckNow: String { String(localized: "updates.settings.checkNow") }
}
