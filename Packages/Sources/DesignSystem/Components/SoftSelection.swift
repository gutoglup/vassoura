import AppKit
import SwiftUI

extension View {
  /// A lighter selection than the system's solid one, still in the color chosen
  /// in System Settings. The list keeps its own selection and arrow keys.
  public func softSelection(_ isSelected: Bool) -> some View {
    background(HighlightOff())
      .listRowBackground(
        RoundedRectangle(cornerRadius: Spacing.small)
          .fill(Palette.softSelection)
          .padding(.horizontal, Spacing.small)
          .opacity(isSelected ? 1 : 0)
      )
  }
}

/// SwiftUI's list has no way to turn off its table's highlight.
private struct HighlightOff: NSViewRepresentable {
  func makeNSView(context: Context) -> Finder { Finder() }

  func updateNSView(_ view: Finder, context: Context) { view.turnOff() }

  final class Finder: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      turnOff()
    }

    func turnOff() {
      // After the current pass, when the row is inside its table.
      DispatchQueue.main.async { [weak self] in
        var view = self?.superview
        while let current = view, !(current is NSTableView) { view = current.superview }
        (view as? NSTableView)?.selectionHighlightStyle = .none
      }
    }
  }
}
