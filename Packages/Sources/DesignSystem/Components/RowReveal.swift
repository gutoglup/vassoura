import SwiftUI

/// How a row of a list is coming or going.
public enum RowMotion: Equatable, Sendable {
  case entering
  case leaving
}

/// Grows a whole list row in, and shrinks it out, by animating its height.
///
/// A macOS `List` inserts and removes rows at once, whatever the animation.
/// Changing the height of the row frame by frame makes its table follow.
private struct RowReveal: ViewModifier {
  let motion: RowMotion?
  let animation: Animation?

  @State private var height: CGFloat = 0
  @State private var progress: CGFloat

  init(motion: RowMotion?, animation: Animation?) {
    self.motion = motion
    self.animation = animation
    // Only a row that was just opened starts closed, not one scrolled into view.
    _progress = State(initialValue: motion == .entering && animation != nil ? 0 : 1)
  }

  func body(content: Content) -> some View {
    content
      // The list's own space around a row would not shrink with it.
      .padding(.vertical, Spacing.xSmall)
      .fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
      .modifier(PartialHeight(height: height, progress: progress))
      .opacity(progress)
      .listRowInsets(.vertical, 0)
      .onAppear {
        withAnimation(animation) { progress = motion == .leaving ? 0 : 1 }
      }
      .onChange(of: motion) {
        withAnimation(animation) { progress = motion == .leaving ? 0 : 1 }
      }
  }
}

private struct PartialHeight: ViewModifier, @preconcurrency Animatable {
  let height: CGFloat
  var progress: CGFloat

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  /// A row at rest keeps its own height, so what is inside can change it.
  func body(content: Content) -> some View {
    content
      .frame(height: progress < 1 ? max(height * progress, 0) : nil, alignment: .top)
      .clipped()
  }
}

extension View {
  public func rowReveal(_ motion: RowMotion?, animation: Animation?) -> some View {
    modifier(RowReveal(motion: motion, animation: animation))
  }
}
