import SwiftUI

/// "3 months ago". The app's text is English, so its dates are too, whatever
/// the language of the Mac. Sizes still follow the person's region.
public enum RelativeDate {
  public static let style = Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "en_US"))
}

/// One line of the folder list: name, owner, last use, size and status.
///
/// The list is the center of the app, so this row is deliberately plain:
/// no colored blocks, just text that reads fast.
public struct FolderRow: View {
  let name: String
  let owner: String?
  let lastUsed: Date?
  let sizeInBytes: Int64
  let status: SweepStatus
  let summary: String?

  /// `summary` replaces the "owner · last use" line when there is more to say.
  public init(
    name: String,
    owner: String?,
    lastUsed: Date?,
    sizeInBytes: Int64,
    status: SweepStatus,
    summary: String? = nil
  ) {
    self.name = name
    self.owner = owner
    self.lastUsed = lastUsed
    self.sizeInBytes = sizeInBytes
    self.status = status
    self.summary = summary
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text(name)
          .font(Typography.rowTitle)
          .foregroundStyle(Palette.primaryText)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(name)
        Text(details)
          .font(Typography.rowDetail)
          .foregroundStyle(Palette.secondaryText)
          .lineLimit(1)
      }
      Spacer(minLength: Spacing.large)
      // Fixed columns, so badges and sizes scan straight down.
      StatusBadge(status)
        .fixedSize()
        .frame(width: 112, alignment: .leading)
      Text(sizeInBytes, format: .byteCount(style: .file))
        .font(Typography.size)
        .foregroundStyle(Palette.primaryText)
        .frame(width: 80, alignment: .trailing)
    }
    .padding(.vertical, Spacing.small)
    .accessibilityElement(children: .combine)
  }

  private var details: String {
    if let summary { return summary }
    let ownerText = owner ?? "Unknown owner"
    guard let lastUsed else { return ownerText }
    let relative = lastUsed.formatted(RelativeDate.style)
    return "\(ownerText) · used \(relative)"
  }
}

#Preview {
  List {
    FolderRow(
      name: "DerivedData",
      owner: "Xcode",
      lastUsed: .now.addingTimeInterval(-86_400 * 12),
      sizeInBytes: 18_400_000_000,
      status: .canSweep
    )
    FolderRow(
      name: "com.example.unknown",
      owner: nil,
      lastUsed: nil,
      sizeInBytes: 2_100_000_000,
      status: .review
    )
    FolderRow(
      name: "Documents",
      owner: "You",
      lastUsed: .now,
      sizeInBytes: 54_000_000_000,
      status: .protected
    )
  }
  .frame(width: 640)
}
