import SwiftUI

/// A command to run in Terminal, with a button that copies it. It only shows
/// and copies: running it is up to the person.
public struct CommandLine: View {
  let command: String
  let label: LocalizedStringResource?
  let note: LocalizedStringResource?
  let copy: () -> Void
  @State private var copies = 0
  @State private var isCopied = false

  /// `label` comes before the command, and `note` below it.
  public init(
    _ command: String, label: LocalizedStringResource? = nil, note: LocalizedStringResource? = nil,
    copy: @escaping () -> Void
  ) {
    self.command = command
    self.label = label
    self.note = note
    self.copy = copy
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
        if let label {
          Text(label)
            .detailStyle()
        }
        Text(command)
          .font(Typography.command)
          .textSelection(.enabled)
        Button {
          copy()
          copies += 1
        } label: {
          Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
            .frame(width: Spacing.large)
        }
        .buttonStyle(.borderless)
        .help(Text(.commandLineCopyButton))
        .accessibilityLabel(Text(.commandLineCopyButton))
        if isCopied {
          Text(.commandLineCopied).detailStyle()
        }
      }
      if let note {
        Text(note)
          .detailStyle()
      }
    }
    .task(id: copies) {
      guard copies > 0 else { return }
      isCopied = true
      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled { isCopied = false }
    }
  }
}
