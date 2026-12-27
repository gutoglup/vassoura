import Foundation

/// The language a model is asked to explain in: the one the app is showing,
/// which can differ from the region of the Mac.
enum AnswerLanguage {
  static var current: String { Bundle.main.preferredLocalizations.first ?? "en" }

  /// Only the sentence a person reads is translated: the rest is read by the app.
  static func instruction(_ language: String) -> String {
    let name = Locale(identifier: "en").localizedString(forIdentifier: language) ?? language
    return "Write the explanation in \(name). Keep JSON keys, kind values and product names as they are."
  }
}
