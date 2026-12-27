import SwiftUI

/// Indents a row of a tree, with a line down each level it is inside.
public struct TreeIndent: ViewModifier {
  let depth: Int

  public func body(content: Content) -> some View {
    content
      .padding(.leading, CGFloat(depth) * Spacing.xLarge)
      .background(alignment: .leading) {
        HStack(spacing: 0) {
          ForEach(0..<depth, id: \.self) { _ in
            Rectangle()
              .fill(Palette.separator)
              .frame(width: 1)
              // Under the chevron of the level it comes from.
              .frame(width: Spacing.xLarge, alignment: .center)
          }
        }
        .padding(.leading, -Spacing.xSmall)
        // Reaches the lines of the rows above and below.
        .padding(.vertical, -Spacing.xSmall)
        .accessibilityHidden(true)
      }
  }
}

extension View {
  public func treeIndent(_ depth: Int) -> some View {
    modifier(TreeIndent(depth: depth))
  }
}
