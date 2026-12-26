import SwiftUI

/// Text styles. They follow the system's Dynamic Type sizes.
public enum Typography {
  /// Free space and "ready to sweep" totals at the top of the window.
  public static let headline = Font.system(.title2, design: .rounded, weight: .semibold)
  /// Folder names in the list.
  public static let rowTitle = Font.system(.body, weight: .medium)
  /// Owner, last use and other details under a row title.
  public static let rowDetail = Font.system(.callout)
  /// Sizes, aligned in a column.
  public static let size = Font.system(.body, design: .rounded, weight: .semibold).monospacedDigit()
  /// Status badges.
  public static let badge = Font.system(.subheadline, weight: .semibold)
  /// Commands to type in Terminal.
  public static let command = Font.system(.callout, design: .monospaced)
}

/// Spacing steps, on a 4-point grid.
public enum Spacing {
  public static let xSmall: CGFloat = 4
  public static let small: CGFloat = 8
  public static let medium: CGFloat = 12
  public static let large: CGFloat = 16
  public static let xLarge: CGFloat = 24
}
