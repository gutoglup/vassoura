import SwiftUI

/// One folder on the map. Plain values only: the caller decides what they mean.
public struct FolderMapItem: Identifiable, Equatable, Sendable {
  public let id: String
  public let name: String
  /// Size in bytes; the area of the tile is proportional to it.
  public let size: Int64
  public let status: SweepStatus

  public init(id: String, name: String, size: Int64, status: SweepStatus) {
    self.id = id
    self.name = name
    self.size = size
    self.status = status
  }
}

/// A map of folders where area is size and color is status.
///
/// Prototype: no selection, drilling or "Other" group yet. The status icon
/// carries the meaning too, so color is never the only cue.
public struct FolderMapView: View {
  private let items: [FolderMapItem]

  public init(items: [FolderMapItem]) {
    self.items = items
  }

  public var body: some View {
    GeometryReader { proxy in
      let rects = TreemapLayout.layout(
        weights: items.map { Double($0.size) },
        in: CGRect(origin: .zero, size: proxy.size)
      )
      ZStack(alignment: .topLeading) {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          let rect = rects[index]
          tile(item)
            .frame(width: max(rect.width - 2, 0), height: max(rect.height - 2, 0))
            .position(x: rect.midX, y: rect.midY)
        }
      }
    }
  }

  private func tile(_ item: FolderMapItem) -> some View {
    RoundedRectangle(cornerRadius: 4)
      .fill(item.status.fill)
      .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(item.status.color, lineWidth: 1))
      .overlay(alignment: .topLeading) {
        HStack(spacing: 4) {
          Image(systemName: item.status.systemImage)
          Text(item.name).lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(item.status.color)
        .padding(4)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(item.name), \(item.status.title)")
  }
}

/// A sample tree for the prototype, so the map can be shown without a scan.
public enum FolderMapSample {
  public static let items: [FolderMapItem] = [
    FolderMapItem(id: "derived", name: "DerivedData", size: 14_200_000_000, status: .canSweep),
    FolderMapItem(id: "photos", name: "Photos Library", size: 9_800_000_000, status: .protected),
    FolderMapItem(id: "downloads", name: "Downloads", size: 6_100_000_000, status: .review),
    FolderMapItem(id: "caches", name: "Caches", size: 4_300_000_000, status: .canSweep),
    FolderMapItem(id: "projects", name: "Projects", size: 3_700_000_000, status: .protected),
    FolderMapItem(id: "simulators", name: "CoreSimulator", size: 2_900_000_000, status: .canSweep),
    FolderMapItem(id: "logs", name: "Logs", size: 900_000_000, status: .canSweep),
    FolderMapItem(id: "misc", name: "Misc", size: 400_000_000, status: .review),
  ]
}

#Preview {
  FolderMapView(items: FolderMapSample.items)
    .frame(width: 640, height: 400)
    .padding()
}
