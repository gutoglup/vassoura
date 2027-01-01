import ComposableArchitecture
import Foundation
import ScanKit

extension FoldersFeature {
  /// Growth since about a week ago: the card, its list and the way to a folder in it.
  func reduceGrowth(_ action: Action, _ state: inout State) -> Effect<Action> {
    switch action {
    case let .growthLoaded(growth):
      state.growth = growth
      return .none

    case .growthTapped:
      state.isShowingGrowth = true
      return .none

    case .growthDismissed:
      state.isShowingGrowth = false
      return .none

    case let .growthFolderTapped(path):
      // Opens the way to the folder and selects it, as a search result does.
      state.isShowingGrowth = false
      guard !path.isEmpty else { return .none }
      let ancestors = (1...path.count).map { Array(path.prefix($0)) }
      for folder in ancestors {
        state.expanded.insert(folder)
        state.loadFailed.remove(folder)
      }
      rebuild(&state)
      return .merge([.send(.rowSelected(path))] + ancestors.map { load($0) })
    default:
      return .none
    }
  }

  /// Compares the folder with about a week ago. Nothing is shown until it is read.
  func loadGrowth(_ root: URL) -> Effect<Action> {
    .run { [scanHistory, rules] send in
      await send(.growthLoaded(try? await ScanGrowth.load(root: root, history: scanHistory, rules: rules)))
    }
  }
}
