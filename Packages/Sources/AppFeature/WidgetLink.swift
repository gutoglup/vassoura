import Foundation

/// The links the widget opens. The widget target writes the same scheme
/// and host itself, because it does not import this module.
public enum WidgetLink {
  public static let scheme = "vassoura"
  public static let sweep = URL(string: "\(scheme)://sweep") ?? URL(filePath: "/")

  /// The section a link opens, or nil for a link this app does not know.
  public static func section(for url: URL) -> AppFeature.Section? {
    guard url.scheme == scheme, url.host() == "sweep" else { return nil }
    return .sweep
  }
}
