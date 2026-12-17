import SwiftUI

/// A small pill with the row's status, in its color.
public struct StatusBadge: View {
  let status: SweepStatus

  public init(_ status: SweepStatus) {
    self.status = status
  }

  public var body: some View {
    Label(status.title, systemImage: status.systemImage)
      .font(Typography.badge)
      .foregroundStyle(status.color)
      .padding(.horizontal, Spacing.small)
      .padding(.vertical, Spacing.xSmall / 2)
      .background(status.color.opacity(0.14), in: Capsule())
      .accessibilityElement(children: .combine)
  }
}

#Preview {
  HStack {
    ForEach(SweepStatus.allCases, id: \.self) { StatusBadge($0) }
  }
  .padding()
}
