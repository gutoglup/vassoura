import SwiftUI

/// Opens and closes a part of a list row by animating its height.
///
/// A macOS `List` resizes a row at once. Changing the height frame by frame
/// makes the table follow it, so rows below slide instead of jumping.
public struct Reveal<Content: View>: View {
  let isOpen: Bool
  let animation: Animation?
  let content: Content

  /// Kept while closing, then removed.
  @State private var isMounted = false
  @State private var height: CGFloat = 0
  @State private var progress: CGFloat = 0

  /// Without an `animation`, as with Reduce Motion, it opens and closes at once.
  public init(isOpen: Bool, animation: Animation?, @ViewBuilder content: () -> Content) {
    self.isOpen = isOpen
    self.animation = animation
    self.content = content()
  }

  public var body: some View {
    Group {
      if isOpen || isMounted {
        content
          .fixedSize(horizontal: false, vertical: true)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { new in
            // What is inside changes size too, such as an answer arriving.
            withAnimation(progress == 1 ? animation : nil) { height = new }
          }
          .modifier(AnimatedHeight(height: height * progress))
          .clipped()
          .opacity(progress)
          .onAppear {
            isMounted = true
            withAnimation(animation) { progress = 1 }
          }
      }
    }
    .onChange(of: isOpen) {
      if isOpen {
        withAnimation(animation) { progress = 1 }
      } else {
        withAnimation(animation) {
          progress = 0
        } completion: {
          if !isOpen { isMounted = false }
        }
      }
    }
  }
}

private struct AnimatedHeight: ViewModifier, @preconcurrency Animatable {
  var height: CGFloat

  var animatableData: CGFloat {
    get { height }
    set { height = newValue }
  }

  func body(content: Content) -> some View {
    content.frame(height: max(height, 0), alignment: .top)
  }
}
