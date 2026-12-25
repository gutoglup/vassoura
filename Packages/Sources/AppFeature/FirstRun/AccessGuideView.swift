import DesignSystem
import SwiftUI

/// How to turn on Full Disk Access. The pictures are sketches on purpose: they
/// don't imitate System Settings or suggest access was granted.
struct AccessGuideView: View {
  let notNow: () -> Void
  let openSettings: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.large) {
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
      HStack(alignment: .top, spacing: Spacing.medium) {
        step(
          String(localized: "1. Open the setting"),
          String(localized: "In Privacy & Security, choose Full Disk Access.")
        ) {
          placeholder
          Text("Full Disk Access")
            .font(Typography.rowDetail.bold())
            .padding(.horizontal, Spacing.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.35), in: RoundedRectangle(cornerRadius: Spacing.xSmall))
          placeholder
        }
        step(
          String(localized: "2. Turn on Vassoura"),
          String(localized: "macOS asks for your password or Touch ID.")
        ) {
          placeholder
          HStack {
            Text(verbatim: "Vassoura").font(Typography.rowDetail.bold())
            Spacer()
            Image(systemName: "switch.2").foregroundStyle(Color.accentColor)
          }
          placeholder
        }
        step(
          String(localized: "Not in the list?"),
          String(localized: "Click +, choose Vassoura in Applications, then turn it on.")
        ) {
          placeholder
          placeholder
          Image(systemName: "plus")
            .padding(Spacing.xSmall)
            .overlay(RoundedRectangle(cornerRadius: Spacing.xSmall).stroke(Color.accentColor, lineWidth: 2))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      HStack {
        Text("macOS may ask to quit and reopen Vassoura.")
          .detailStyle()
        Spacer()
        Button("Not Now", action: notNow)
          .keyboardShortcut(.cancelAction)
        Button("Open System Settings", action: openSettings)
          .buttonStyle(.borderedProminent)
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 640)
  }

  private var placeholder: some View {
    Capsule()
      .fill(Palette.secondaryText.opacity(0.25))
      .frame(width: 100, height: 6)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func step(
    _ title: String, _ detail: String, @ViewBuilder sketch: () -> some View
  ) -> some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      VStack(spacing: Spacing.medium, content: sketch)
        .padding(Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: 110)
        .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
        // The fill alone is lost against a light sheet.
        .overlay(RoundedRectangle(cornerRadius: Spacing.small).stroke(Palette.secondaryText.opacity(0.25)))
        .accessibilityHidden(true)
      Text(title).font(Typography.rowTitle)
      Text(detail)
        .detailStyle()
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
