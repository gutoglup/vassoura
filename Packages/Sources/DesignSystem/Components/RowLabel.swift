import SwiftUI

/// The name of a row, cut in the middle when too long, over its details.
public struct RowLabel<Details: View>: View {
  let name: String
  let help: String
  let details: Details

  public init(_ name: String, help: String? = nil, @ViewBuilder details: () -> Details) {
    self.name = name
    self.help = help ?? name
    self.details = details()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
      Text(name)
        .font(Typography.rowTitle)
        .foregroundStyle(Palette.primaryText)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(help)
      details
    }
  }
}
