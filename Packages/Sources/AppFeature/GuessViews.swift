import ClassifierKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The part of a folder's detail that comes from AI, marked as a guess.
struct GuessSection: View {
  let status: GuessFeature.Status
  let ask: () -> Void
  let showSent: () -> Void

  var body: some View {
    switch status {
    case .hidden:
      EmptyView()
    case .available:
      Button("Ask AI…", action: ask)
    case .asking:
      // About the height of an answer, so the list moves once.
      card(minHeight: Spacing.xLarge * 5) {
        HStack(spacing: Spacing.small) {
          badge
          ProgressView().controlSize(.small)
          Text("Asking…").detailStyle()
        }
      }
    case let .failed(message):
      HStack(spacing: Spacing.small) {
        Text(message).detailStyle()
        Button("Try Again", action: ask)
      }
    case .limitReached:
      Text("No more AI questions for this scan. The limit is in Settings.")
        .detailStyle()
    case let .answered(record):
      if let answer = record.answer { guess(answer, record) }
    }
  }

  private var badge: some View {
    Label("AI guess", systemImage: "sparkle")
      .font(Typography.badge)
      .padding(.horizontal, Spacing.small)
      .padding(.vertical, Spacing.xSmall / 2)
      .overlay(Capsule().strokeBorder(Palette.secondaryText, style: StrokeStyle(lineWidth: 1, dash: [3])))
  }

  private func card(minHeight: CGFloat? = nil, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: Spacing.medium, content: content)
      .padding(Spacing.medium)
      .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
      .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
      .overlay(RoundedRectangle(cornerRadius: Spacing.small).strokeBorder(Palette.separator))
  }

  private func guess(_ answer: Classification, _ record: SentRecord) -> some View {
    card {
      HStack(spacing: Spacing.small) {
        badge
        Text("From \(record.provider.title), \(record.date.formatted(RelativeDate.style)). It can be wrong.")
          .detailStyle()
      }
      Text(answer.explanation)
        .font(Typography.rowDetail)
        .fixedSize(horizontal: false, vertical: true)
      Grid(alignment: .leading, horizontalSpacing: Spacing.large, verticalSpacing: Spacing.small) {
        GridRow {
          Text("Created by").detailStyle()
          Text(answer.owner ?? String(localized: "Not identified")).font(Typography.rowDetail)
        }
        GridRow {
          Text("Confidence of the guess").detailStyle()
          ConfidenceBar(answer.confidenceLevel, word: answer.confidenceWord.capitalized)
        }
      }
      HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
        Text("The folder stays marked Review and is never selected for you.")
          .detailStyle()
        Spacer(minLength: Spacing.medium)
        Button("What Was Sent…", action: showSent)
          .buttonStyle(.link)
          .font(Typography.rowDetail)
      }
    }
  }
}

extension Classification {
  var confidenceLevel: ConfidenceBar.Level {
    confidence < 0.4 ? .low : confidence < 0.75 ? .medium : .high
  }

  var confidenceWord: String {
    switch confidenceLevel {
    case .low: String(localized: """
      low
      """)
    case .medium: String(localized: """
      medium
      """)
    case .high: String(localized: """
      high
      """)
    }
  }
}

/// The first request that leaves the Mac, shown whole before it goes.
struct SendConfirmationView: View {
  let confirmation: GuessFeature.Confirmation
  let send: () -> Void
  let dontSend: () -> Void

  private var recipient: String {
    confirmation.settings.provider == .anthropic ? "Anthropic" : confirmation.settings.destination
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
      Heading(
        String(localized: "Send this to \(recipient)?"),
        subtitle: String(localized: """
          This is the first request that leaves your Mac. Below is the whole message, word for \
          word. Nothing inside your files is included.
          """)
      )
      MessageBox(confirmation.message)
        .frame(height: 260)
      Text(
        String(localized: """
        After this, up to \(confirmation.settings.requestsPerScan) requests per scan go to \
        this address without asking, one for each unrecognized folder you select. If you \
        change the provider or its address, Vassoura asks again. Every request is kept in What \
        Was Sent.
        """)
      )
      .detailStyle()
      .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Don't Send", role: .cancel, action: dontSend)
          .keyboardShortcut(.cancelAction)
        Button("Send", action: send)
          .primaryButton()
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 540)
  }
}

/// Text exactly as it travels.
struct MessageBox: View {
  let text: String

  init(_ text: String) {
    self.text = text
  }

  var body: some View {
    ScrollView {
      Text(text)
        .font(Typography.rowDetail.monospaced())
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.medium)
    }
    .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
  }
}
