import CleanKit
import Foundation

extension CleanMethod {
  var title: String {
    switch self {
    case .trash: "Move to Trash"
    case .officialCommand: "Official Command"
    case .deletePermanently: "Delete Permanently"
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
  count == 1 ? "1 item" : "\(count) items"
}
