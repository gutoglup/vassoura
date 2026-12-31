import DesignSystem
import ScanKit
import SwiftUI

extension FoldersView {
  /// Sheet with the list of what grew; closing it sends `growthDismissed`.
  var growthListShown: Binding<Bool> {
    Binding(get: { folders.isShowingGrowth }, set: { if !$0 { folders.send(.growthDismissed) } })
  }

  @ViewBuilder
  var growthList: some View {
    if let growth = folders.growth {
      GrowthListView(
        growth: growth, size: size,
        select: { folders.send(.growthFolderTapped($0)) },
        done: { folders.send(.growthDismissed) }
      )
    }
  }

  func growthNothing(_ growth: ScanGrowth) -> some View {
    let date = growth.baseline.finishedAt.formatted(date: .abbreviated, time: .omitted)
    return Label(String(localized: .foldersGrowthNothing(date: date)), systemImage: "checkmark.circle")
      .foregroundStyle(.secondary)
  }

  @ViewBuilder
  func growthCard(_ growth: ScanGrowth) -> some View {
    if !growth.grew.isEmpty {
      Button {
        folders.send(.growthTapped)
      } label: {
        SummaryCard(
          sinceTitle(growth),
          value: String(localized: .foldersGrowthValue(size: size(growth.grownBytes))),
          detail: growthDetail(growth), systemImage: "chart.line.uptrend.xyaxis", tint: Palette.review
        )
      }
      .buttonStyle(.plain)
      .accessibilityHint(Text(.foldersGrowthCardHint))
    }
  }

  func growthDetail(_ growth: ScanGrowth) -> String {
    let names = growth.namedFolders.compactMap(\.path.last).joined(separator: ", ")
    guard growth.isApproximate else { return names }
    return names + " · " + String(localized: .foldersGrowthApproximate)
  }

  /// "Since last week" when the comparison is about a week back, else the date compared with.
  func sinceTitle(_ growth: ScanGrowth) -> String {
    let gap = growth.latest.finishedAt.timeIntervalSince(growth.baseline.finishedAt)
    if abs(gap - ScanBaseline.week) <= 2 * 86_400 {
      return String(localized: .foldersGrowthSinceWeek)
    }
    let date = growth.baseline.finishedAt.formatted(date: .abbreviated, time: .omitted)
    return String(localized: .foldersGrowthSinceDate(date: date))
  }
}
