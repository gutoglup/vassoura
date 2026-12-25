import SwiftUI

/// A size on disk. As a column, sizes line up on the right, row after row.
public struct SizeText: View {
  static let columnWidth: CGFloat = 80

  let bytes: Int64
  let isColumn: Bool

  public init(_ bytes: Int64, isColumn: Bool = false) {
    self.bytes = bytes
    self.isColumn = isColumn
  }

  public var body: some View {
    Text(bytes, format: .byteCount(style: .file))
      .font(Typography.size)
      .frame(width: isColumn ? Self.columnWidth : nil, alignment: .trailing)
  }
}

/// The status badge in a fixed column, so badges scan straight down.
public struct StatusColumn: View {
  let status: SweepStatus

  public init(_ status: SweepStatus) {
    self.status = status
  }

  public var body: some View {
    StatusBadge(status)
      .fixedSize()
      .frame(width: 112, alignment: .leading)
  }
}
