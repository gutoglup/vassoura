import AppKit
@testable import DesignSystem
import SwiftUI
import Testing

struct PaletteTests {
  private static let pairs: [(text: Color, fill: Color)] = SweepStatus.allCases.map { ($0.color, $0.fill) } + [
    (Palette.onAccent, Palette.accent)
  ]

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func everyLabelReadsOnItsFill(_ name: NSAppearance.Name) throws {
    let appearance = try #require(NSAppearance(named: name))
    for pair in Self.pairs {
      let text = try luminance(pair.text, in: appearance)
      let fill = try luminance(pair.fill, in: appearance)
      #expect((max(text, fill) + 0.05) / (min(text, fill) + 0.05) >= 4.5)
    }
  }

  private func luminance(_ color: Color, in appearance: NSAppearance) throws -> Double {
    var resolved: NSColor?
    appearance.performAsCurrentDrawingAppearance { resolved = NSColor(color).usingColorSpace(.sRGB) }
    let rgb = try #require(resolved)
    #expect(rgb.alphaComponent == 1)
    let linear = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { value in
      value <= 0.04045 ? Double(value) / 12.92 : pow((Double(value) + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }
}
