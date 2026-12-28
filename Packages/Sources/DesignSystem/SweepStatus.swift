import SwiftUI

/// The verdict shown on every row of the list.
public enum SweepStatus: String, CaseIterable, Sendable {
  /// Recognized by a rule and safe to remove; starts selected.
  case canSweep
  /// Unknown, explained by AI, or risky; starts unselected.
  case review
  /// User data or a protected folder; can never be selected.
  case protected

  public var title: String {
    switch self {
    case .canSweep: String(localized: .sweepStatusCanSweep)
    case .review: String(localized: .sweepStatusReview)
    case .protected: String(localized: .sweepStatusProtected)
    }
  }

  public var systemImage: String {
    switch self {
    case .canSweep: "checkmark.circle.fill"
    case .review: "exclamationmark.circle.fill"
    case .protected: "lock.fill"
    }
  }

  public var fill: Color {
    switch self {
    case .canSweep: Palette.canSweepFill
    case .review: Palette.reviewFill
    case .protected: Palette.protectedFill
    }
  }

  public var color: Color {
    switch self {
    case .canSweep: Palette.canSweep
    case .review: Palette.review
    case .protected: Palette.protected
    }
  }
}
