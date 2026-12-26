import CleanKit
import DesignSystem
import SwiftUI

/// The items of one method, as listed by the review and the simulation.
struct MethodList: View {
  let title: String
  let note: String
  let systemImage: String
  let method: CleanMethod
  let items: [SweepFeature.Planned]

  var body: some View {
    if !items.isEmpty {
      HStack(alignment: .top, spacing: Spacing.medium) {
        Image(systemName: systemImage)
          .frame(width: Spacing.xLarge)
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
          HStack {
            Text(title).font(Typography.rowTitle)
            Spacer()
            SizeText(items.total)
          }
          Text(note)
            .font(Typography.rowDetail)
            .fixedSize(horizontal: false, vertical: true)
          ForEach(items) { planned in
            HStack {
              if method == .officialCommand, let command = planned.item.command {
                Text(command.line).font(Typography.command)
              } else {
                Text(planned.item.name)
                  .help(planned.item.url.path(percentEncoded: false))
              }
              Spacer()
              Text(size(planned.item.sizeInBytes)).monospacedDigit()
            }
            .detailStyle()
          }
        }
      }
      .foregroundStyle(
        AnyShapeStyle(method == .deletePermanently ? Palette.destructive : Palette.primaryText)
      )
    }
  }
}
