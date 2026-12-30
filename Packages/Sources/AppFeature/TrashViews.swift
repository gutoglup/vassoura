import CleanKit
import DesignSystem
import SwiftUI

/// "Move to Trash" under the selected folder, or why it isn't offered.
struct RemovalSection: View {
  let removal: FoldersFeature.Removal?
  let isMoving: Bool
  let trash: () -> Void
  let checkAgain: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      HStack(spacing: Spacing.small) {
        Button(.foldersDetailMoveToTrashButton, systemImage: "trash", action: trash)
          .disabled(isMoving || removal?.status != .available)
        if isMoving || removal?.status == .reviewing {
          ProgressView()
            .controlSize(.small)
          Text(isMoving ? .foldersDetailMoveToTrashMoving : .foldersDetailMoveToTrashChecking)
            .detailStyle()
        }
      }
      if case let .refused(refusal) = removal?.status {
        Text(refusal.message)
          .detailStyle()
          .fixedSize(horizontal: false, vertical: true)
        Button(.foldersDetailMoveToTrashCheckAgainButton, action: checkAgain)
          .buttonStyle(.link)
      }
    }
  }
}

/// The last look before a folder picked by hand goes to the Trash. Return and
/// Escape both cancel: any folder can be picked, so moving it takes a click.
struct TrashConfirmationView: View {
  let confirmation: FoldersFeature.Confirmation
  let cancel: () -> Void
  let confirm: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.large) {
      Heading(
        String(localized: .foldersTrashConfirmationTitle(name: confirmation.name)),
        subtitle: String(localized: .foldersTrashConfirmationSize(size: size))
      )
      Text(confirmation.review.folder.path(percentEncoded: false))
        .font(.callout.monospaced())
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
      if confirmation.review.isUnrecognized {
        Label(.foldersTrashConfirmationUnrecognized, systemImage: "exclamationmark.triangle")
          .foregroundStyle(Palette.review)
      } else {
        Text(confirmation.explanation)
          .fixedSize(horizontal: false, vertical: true)
      }
      if confirmation.review.isInRepository {
        Label(.foldersTrashConfirmationRepository, systemImage: "exclamationmark.triangle")
          .foregroundStyle(Palette.review)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(.foldersTrashConfirmationDetail)
        .detailStyle()
      HStack {
        Spacer()
        Button(.sweepReviewCancelButton, action: cancel)
          .keyboardShortcut(.defaultAction)
        Button(.foldersTrashConfirmationConfirmButton, action: confirm)
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 520, alignment: .leading)
    .onExitCommand(perform: cancel)
  }

  private var size: String {
    confirmation.review.sizeInBytes.formatted(.byteCount(style: .file))
  }
}
