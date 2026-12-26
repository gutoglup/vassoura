import SwiftUI

extension View {
  /// The main action of a screen: the only button filled with the accent.
  public func primaryButton() -> some View {
    buttonStyle(PrimaryButton())
  }
}

/// The system's prominent button with a dark label. macOS draws that label
/// white, and ignores a color set outside of it.
private struct PrimaryButton: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      PrimaryLabel { configuration.label }
    }
    .buttonStyle(.borderedProminent)
    .tint(Palette.accent)
  }
}

private struct PrimaryLabel<Content: View>: View {
  @ViewBuilder var content: Content

  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.appearsActive) private var appearsActive

  /// Disabled or in the background the button is gray, and the system's label
  /// color reads better on it than the dark one.
  private var style: AnyShapeStyle {
    isEnabled && appearsActive ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary.opacity(isEnabled ? 1 : 0.4))
  }

  var body: some View {
    content.foregroundStyle(style)
  }
}
