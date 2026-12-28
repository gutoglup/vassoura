import CleanKit
import Foundation

extension CleanMethod {
  var title: String {
    switch self {
    case .trash: String(localized: .sweepMethodTrash)
    case .officialCommand: String(localized: .sweepMethodOfficialCommand)
    case .deletePermanently: String(localized: .sweepMethodDeletePermanently)
    }
  }
}

extension [SweepFeature.Planned] {
  var total: Int64 { reduce(0) { $0 + $1.item.sizeInBytes } }

  func using(_ method: CleanMethod) -> Self { filter { $0.method == method } }
}

func size(_ bytes: Int64) -> String {
  bytes.formatted(.byteCount(style: .file))
}

func itemCount(_ count: Int) -> String {
  String(localized: .sweepItemsCount(count: count))
}
