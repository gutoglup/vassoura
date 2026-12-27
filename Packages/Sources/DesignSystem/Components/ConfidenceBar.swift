import SwiftUI

/// Three steps of confidence: red, orange or green, with the word beside them.
public struct ConfidenceBar: View {
  public enum Level: Int, CaseIterable, Sendable {
    case low = 1
    case medium
    case high

    var color: Color {
      switch self {
      case .low: Palette.confidenceLow
      case .medium: Palette.confidenceMedium
      case .high: Palette.confidenceHigh
      }
    }
  }

  let level: Level
  let word: String

  public init(_ level: Level, word: String) {
    self.level = level
    self.word = word
  }

  public var body: some View {
    HStack(spacing: Spacing.small) {
      HStack(spacing: Spacing.xSmall / 2) {
        ForEach(Level.allCases, id: \.self) { step in
          Capsule()
            .fill(step.rawValue <= level.rawValue ? level.color : Palette.separator)
            .frame(width: Spacing.xLarge, height: Spacing.xSmall + 2)
        }
      }
      .accessibilityHidden(true)
      Text(word)
        .font(Typography.rowDetail)
    }
    .accessibilityElement(children: .combine)
  }
}
