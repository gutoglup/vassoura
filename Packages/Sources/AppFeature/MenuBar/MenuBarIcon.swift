import AppKit

/// The menu bar item as one template image: a broom, the free space and, when
/// it is low, a warning mark. A menu bar label shows only one image and one
/// text, so the three are drawn together.
enum MenuBarIcon {
  static func image(free: String?, isLow: Bool) -> NSImage {
    let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    let text = NSAttributedString(string: free ?? "", attributes: [.font: font])
    let warning = isLow
      ? NSImage(systemSymbolName: "exclamationmark.circle.fill", accessibilityDescription: nil)
      : nil
    let height: CGFloat = 18
    let broom: CGFloat = 16
    let gap: CGFloat = 5
    var width = broom
    if text.length > 0 { width += gap + ceil(text.size().width) }
    if let warning { width += gap + warning.size.width }

    let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
      drawBroom(in: NSRect(x: 0, y: 1, width: broom, height: broom))
      var left = broom + gap
      if text.length > 0 {
        text.draw(at: NSPoint(x: left, y: (height - text.size().height) / 2))
        left += ceil(text.size().width) + gap
      }
      if let warning {
        warning.draw(in: NSRect(origin: NSPoint(x: left, y: (height - warning.size.height) / 2), size: warning.size))
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = [
      "Vassoura",
      free.map { String(localized: .menuBarIconFree(size: $0)) },
      isLow ? String(localized: .menuBarIconBelowLimit) : nil
    ]
      .compactMap { $0 }
      .joined(separator: ", ")
    return image
  }

  /// A handle from the top right and bristles fanning to the bottom left.
  private static func drawBroom(in rect: NSRect) {
    /// A point on a 16-point grid laid over `rect`.
    func point(_ across: CGFloat, _ height: CGFloat) -> NSPoint {
      NSPoint(x: rect.minX + across * rect.width / 16, y: rect.minY + height * rect.height / 16)
    }
    NSColor.black.set()
    let handle = NSBezierPath()
    handle.lineWidth = 2
    handle.lineCapStyle = .round
    handle.move(to: point(14.5, 14.5))
    handle.line(to: point(8, 8))
    handle.stroke()
    let bristles = NSBezierPath()
    bristles.move(to: point(6.2, 10.2))
    bristles.line(to: point(10.2, 6.2))
    bristles.line(to: point(7.5, 1))
    bristles.line(to: point(1, 7.5))
    bristles.close()
    bristles.fill()
  }
}
