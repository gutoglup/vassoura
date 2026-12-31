import AppKit
import DesignSystem
import DiskAccessKit
import RulesKit
import ScanKit
import SwiftUI

/// Where the used space of the disk goes, in lines that add up to it. It opens
/// from the free space figure, so it stays out of the way until asked for.
struct SpaceAccountView: View {
  let reading: SpaceReading?
  let account: SpaceAccount?

  /// Where a line leads, so the person can act on it.
  private enum Way {
    case openTrash, grantAccess, openTimeMachine

    var title: LocalizedStringResource {
      switch self {
      case .openTrash: .foldersSpaceTrashAction
      case .grantAccess: .foldersSpaceUnreadableAction
      case .openTimeMachine: .foldersSpaceSnapshotsAction
      }
    }

    func open() {
      switch self {
      case .openTrash:
        _ = NSWorkspace.shared.open(HomeFolder.real.appending(path: ".Trash", directoryHint: .isDirectory))
      case .grantAccess:
        _ = NSWorkspace.shared.open(DiskAccessClient.settingsURL)
      case .openTimeMachine:
        if let url = URL(string: SpaceAccountView.timeMachineSettings) {
          _ = NSWorkspace.shared.open(url)
        }
      }
    }
  }

  static let timeMachineSettings = "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension"

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      Text(.foldersSpacePopoverTitle)
        .font(Typography.headline)
      if let reading, reading.volume == nil {
        Text(.foldersSpaceUnavailable)
          .foregroundStyle(Palette.secondaryText)
      } else if let account {
        Text(.foldersSpaceUsed(size: size(account.usedBytes)))
          .font(Typography.rowDetail)
          .foregroundStyle(Palette.secondaryText)
        Divider()
        lines(account)
      } else {
        ProgressView()
          .controlSize(.small)
          .frame(maxWidth: .infinity)
      }
    }
    .padding(Spacing.medium)
    .frame(width: 380, alignment: .leading)
  }

  @ViewBuilder
  private func lines(_ account: SpaceAccount) -> some View {
    row(
      String(localized: .foldersSpaceFoldersTitle),
      detail: String(localized: .foldersSpaceFoldersDetail), value: size(account.foldersBytes))
    if account.offersTrash {
      row(
        String(localized: .foldersSpaceTrashTitle),
        detail: String(localized: .foldersSpaceTrashDetail),
        value: account.trashBytes.map(size) ?? unavailable, way: .openTrash)
    }
    row(
      String(localized: .foldersSpacePurgeableTitle),
      detail: String(localized: .foldersSpacePurgeableDetail),
      value: account.purgeableBytes.map(size) ?? unavailable)
    if account.unreadableFolders > 0 {
      row(
        String(localized: .foldersSpaceUnreadableTitle),
        detail: String(localized: .foldersSpaceUnreadableDetail(count: account.unreadableFolders)),
        value: String(localized: .foldersSpaceUnknownSize), way: .grantAccess)
    }
    row(
      String(localized: .foldersSpaceRestTitle),
      detail: String(localized: .foldersSpaceRestDetail), value: size(account.restBytes))
    if account.overlaps {
      Text(.foldersSpaceOverlap)
        .font(Typography.rowDetail)
        .foregroundStyle(Palette.secondaryText)
    }
    if account.offersSnapshots, let count = account.snapshotCount, let oldest = account.oldestSnapshot {
      row(
        String(localized: .foldersSpaceSnapshotsTitle),
        detail: String(
          localized: .foldersSpaceSnapshotsDetail(
            count: count, since: oldest.formatted(date: .abbreviated, time: .omitted))),
        value: nil, way: .openTimeMachine)
    }
  }

  private var unavailable: String { String(localized: .foldersSpaceValueUnavailable) }

  private func row(_ title: String, detail: String, value: String?, way: Way? = nil) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(Typography.rowDetail.weight(.semibold))
        Text(detail)
          .font(Typography.rowDetail)
          .foregroundStyle(Palette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
        if let way {
          Button(way.title) { way.open() }
            .buttonStyle(.link)
            .padding(.top, 2)
        }
      }
      Spacer(minLength: Spacing.small)
      if let value {
        Text(value)
          .font(Typography.rowDetail.monospacedDigit())
      }
    }
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }
}
