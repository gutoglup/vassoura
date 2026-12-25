import AppKit
import DesignSystem
import SwiftUI

/// How to turn on Full Disk Access. The pictures are sketches on purpose: they
/// don't imitate System Settings or suggest access was granted.
struct AccessGuideView: View {
  let notNow: () -> Void
  let openSettings: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.large + Spacing.xSmall) {
      HStack(alignment: .center, spacing: Spacing.large) {
        BroomView(.permission, size: 135)
          // The drawing sits in the lower part of its square.
          .frame(width: 115, height: 92, alignment: .bottom)
          .clipped()
        VStack(alignment: .leading, spacing: Spacing.small) {
          Text("Turn on Full Disk Access")
            .font(.title2.bold())
          Text("""
            This lets Vassoura measure every folder. It still removes nothing without your review, \
            and you can turn it off at any time.
            """)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      HStack(alignment: .top, spacing: Spacing.large) {
        step(
          String(localized: "1. Open the setting"),
          String(localized: "In Privacy & Security, choose Full Disk Access.")
        ) {
          row()
          Text("Full Disk Access")
            .font(Typography.rowDetail.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, Spacing.small)
            .frame(maxWidth: .infinity, minHeight: Spacing.xLarge, alignment: .leading)
            .background(.blue, in: RoundedRectangle(cornerRadius: Spacing.xSmall))
          row()
        }
        step(
          String(localized: "2. Turn on Vassoura"),
          String(localized: "macOS asks for your password or Touch ID.")
        ) {
          row(toggle: true)
          HStack(spacing: Spacing.small) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
              .resizable()
              .frame(width: Spacing.xLarge, height: Spacing.xLarge)
            Text(verbatim: "Vassoura").font(Typography.rowDetail.bold())
            Spacer()
            toggle.overlay(highlight(Capsule()))
          }
          row(toggle: true)
        }
        step(
          String(localized: "Not in the list?"),
          String(localized: "Click +, choose Vassoura in Applications, then turn it on.")
        ) {
          row(toggle: true)
          row(toggle: true)
          HStack(spacing: Spacing.xSmall) {
            listButton("plus").overlay(highlight(RoundedRectangle(cornerRadius: Spacing.xSmall)))
            listButton("minus")
            Spacer()
          }
        }
      }
      HStack {
        Text("macOS may ask to quit and reopen Vassoura.")
          .detailStyle()
        Spacer()
        Button("Not Now", action: notNow)
          .tint(Palette.neutralButton)
          .keyboardShortcut(.cancelAction)
        Button("Open System Settings", action: openSettings)
          .buttonStyle(.borderedProminent)
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 640)
  }

  /// Another app in the list, drawn as blanks.
  private func row(toggle showsToggle: Bool = false) -> some View {
    HStack(spacing: Spacing.small) {
      RoundedRectangle(cornerRadius: Spacing.xSmall)
        .fill(Palette.secondaryText.opacity(0.2))
        .frame(width: Spacing.xLarge, height: Spacing.xLarge)
      Capsule()
        .fill(Palette.secondaryText.opacity(0.25))
        .frame(width: 80, height: 6)
      Spacer()
      if showsToggle { toggle }
    }
  }

  /// A switch that is off: the guide never shows access as granted.
  private var toggle: some View {
    Capsule()
      .fill(Palette.secondaryText.opacity(0.55))
      .frame(width: 32, height: 18)
      .overlay(alignment: .leading) {
        Circle().fill(.white).padding(2)
      }
  }

  private func listButton(_ systemImage: String) -> some View {
    Image(systemName: systemImage)
      .frame(width: Spacing.xLarge, height: Spacing.xLarge)
      .background(Palette.secondaryText.opacity(0.15), in: RoundedRectangle(cornerRadius: Spacing.xSmall))
  }

  /// Where to click.
  private func highlight(_ shape: some Shape) -> some View {
    shape.stroke(.blue, lineWidth: 2).padding(-2)
  }

  private func step(
    _ title: String, _ detail: String, @ViewBuilder sketch: () -> some View
  ) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      VStack(spacing: Spacing.small, content: sketch)
        .padding(Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: 117)
        .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
        // The fill alone is lost against a light sheet.
        .overlay(RoundedRectangle(cornerRadius: Spacing.small).stroke(Palette.secondaryText.opacity(0.25)))
        .accessibilityHidden(true)
        .padding(.bottom, Spacing.small)
      Text(title).font(Typography.rowTitle)
      Text(detail)
        .detailStyle()
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
