import AppKit
import SwiftUI

/// Vassoura's colors. Every color adapts to light and dark mode.
///
/// Use these instead of literal colors, so the look can change in one place.
public enum Palette {
  /// Brand accent: a warm straw yellow, like a broom's bristles.
  public static let accent = Color.adaptive(
    light: NSColor(srgbRed: 0.78, green: 0.55, blue: 0.10, alpha: 1),
    dark: NSColor(srgbRed: 0.95, green: 0.74, blue: 0.30, alpha: 1)
  )

  /// Status: safe to sweep.
  public static let canSweep = Color.adaptive(
    light: NSColor(srgbRed: 0.16, green: 0.55, blue: 0.32, alpha: 1),
    dark: NSColor(srgbRed: 0.40, green: 0.80, blue: 0.52, alpha: 1)
  )

  /// Status: a person should look before sweeping.
  public static let review = Color.adaptive(
    light: NSColor(srgbRed: 0.80, green: 0.42, blue: 0.05, alpha: 1),
    dark: NSColor(srgbRed: 1.00, green: 0.64, blue: 0.30, alpha: 1)
  )

  /// Status: never swept.
  public static let protected = Color.adaptive(
    light: NSColor(srgbRed: 0.40, green: 0.42, blue: 0.48, alpha: 1),
    dark: NSColor(srgbRed: 0.66, green: 0.68, blue: 0.74, alpha: 1)
  )

  public static let primaryText = Color(nsColor: .labelColor)
  public static let secondaryText = Color(nsColor: .secondaryLabelColor)
  public static let separator = Color(nsColor: .separatorColor)
  public static let rowBackground = Color(nsColor: .controlBackgroundColor)
  public static let selectedRowBackground = Color(nsColor: .selectedContentBackgroundColor)
}

extension Color {
  /// A color that switches between `light` and `dark` with the appearance.
  static func adaptive(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .vibrantDark]) == nil ? light : dark
    })
  }
}
