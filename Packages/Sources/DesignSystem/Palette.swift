import AppKit
import SwiftUI

/// Vassoura's colors. Every color adapts to light and dark mode.
///
/// Use these instead of literal colors, so the look can change in one place.
public enum Palette {
  /// The fill of the one primary button on a screen. Never text, status or
  /// selection: those follow the system.
  public static let accent = Color.hex(light: 0xF5A02E, dark: 0xF2BD4D)

  /// The label of the primary button.
  public static let onAccent = Color.hex(light: 0x1D1D1F, dark: 0x1D1D1F)

  /// Links and accent icons on the window.
  public static let accentText = Color.hex(light: 0x8A5E0C, dark: 0xF2BD4D)

  /// Only for what skips the Trash. Moving to the Trash is never red.
  public static let destructive = Color.hex(light: 0xB3261E, dark: 0xFF8F85)

  /// Status: safe to sweep.
  public static let canSweep = Color.adaptive(
    light: NSColor(srgbRed: 0.13, green: 0.46, blue: 0.27, alpha: 1),
    dark: NSColor(srgbRed: 0.40, green: 0.80, blue: 0.52, alpha: 1)
  )

  /// Status: a person should look before sweeping.
  public static let review = Color.adaptive(
    light: NSColor(srgbRed: 0.62, green: 0.33, blue: 0.04, alpha: 1),
    dark: NSColor(srgbRed: 1.00, green: 0.64, blue: 0.30, alpha: 1)
  )

  /// Status: never swept.
  public static let protected = Color.adaptive(
    light: NSColor(srgbRed: 0.38, green: 0.40, blue: 0.46, alpha: 1),
    dark: NSColor(srgbRed: 0.66, green: 0.68, blue: 0.74, alpha: 1)
  )

  /// The pills behind the status badges. Opaque, so that a selected row
  /// doesn't show through and take their contrast.
  public static let canSweepFill = Color.hex(light: 0xE4EEE8, dark: 0x27332C)
  public static let reviewFill = Color.hex(light: 0xF3EAE1, dark: 0x392E25)
  public static let protectedFill = Color.hex(light: 0xECEDEE, dark: 0x393A3F)

  /// Confidence of an AI guess: low, medium and high. Filled shapes only, always
  /// beside the word, so color is never the only signal.
  public static let confidenceLow = Color(nsColor: .systemRed)
  public static let confidenceMedium = Color(nsColor: .systemOrange)
  public static let confidenceHigh = Color(nsColor: .systemGreen)

  /// The figures of the folders summary, beside a symbol and a word.
  public static let freeSpace = Color(nsColor: .systemBlue)
  public static let scannedSpace = Color(nsColor: .systemPurple)

  public static let primaryText = Color(nsColor: .labelColor)
  public static let secondaryText = Color(nsColor: .secondaryLabelColor)
  public static let separator = Color(nsColor: .separatorColor)
  public static let rowBackground = Color(nsColor: .controlBackgroundColor)
  public static let softSelection = Color.accentColor.opacity(0.16)
  public static let selectedRowBackground = Color(nsColor: .selectedContentBackgroundColor)
}

extension Color {
  /// The sRGB values of the design boards, as 0xRRGGBB.
  static func hex(light: UInt32, dark: UInt32) -> Color {
    adaptive(light: .hex(light), dark: .hex(dark))
  }

  /// A color that switches between `light` and `dark` with the appearance.
  static func adaptive(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .vibrantDark]) == nil ? light : dark
    })
  }
}

extension NSColor {
  static func hex(_ value: UInt32) -> NSColor {
    NSColor(
      srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
      green: CGFloat((value >> 8) & 0xFF) / 255,
      blue: CGFloat(value & 0xFF) / 255,
      alpha: 1
    )
  }
}
