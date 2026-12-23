import SwiftUI

extension View {
  /// Secondary text under a title or beside a control.
  public func detailStyle() -> some View {
    font(Typography.rowDetail)
      .foregroundStyle(Palette.secondaryText)
  }
}
