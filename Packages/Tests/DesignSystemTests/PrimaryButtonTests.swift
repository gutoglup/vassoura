import AppKit
import DesignSystem
import SwiftUI
import Testing

@MainActor
struct PrimaryButtonTests {
  private final class Presses {
    var count = 0
  }

  /// The final review is confirmed with Return, so the shortcut has to reach
  /// the button the style draws.
  @Test func keepsTheKeyboardShortcut() throws {
    let presses = Presses()
    let view = Button(action: { presses.count += 1 }, label: { Text(verbatim: "Clean") })
      .keyboardShortcut(.defaultAction)
      .primaryButton()
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true
    )
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.contentView?.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))

    let event = try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
      context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
    ))
    #expect(window.performKeyEquivalent(with: event))
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    #expect(presses.count == 1)
    window.close()
  }
}
