import ComposableArchitecture
import FolderAccessKit
import Foundation
import LogKit

/// The setup of the App Store edition: which folders the app may read, and why.
@Reducer
public struct FolderAccessFeature {
  /// The two ways to give access.
  public enum Mode: Equatable, Sendable, CaseIterable {
    case home
    case choose
  }

  @ObservableState
  public struct State: Equatable {
    public var mode = Mode.home
    public var folders: [AccessFolder] = []
    public var problem: String?

    public init() {}

    public var hasAccess: Bool { folders.contains(where: \.isGranted) }

    /// The rows for the chosen mode. What the home folder doesn't cover is in both.
    public var shown: [AccessFolder] {
      folders.filter { folder in
        switch mode {
        case .home: folder.kind == .home || folder.kind == .simulatorRuntimes
        case .choose: folder.kind != .home
        }
      }
    }
  }

  public enum Action: Equatable {
    case appeared
    case modeSelected(Mode)
    case allowTapped(AccessFolder.Kind)
    case revokeTapped(AccessFolder.Kind)
    case chose(ChooseResult)
    case chooseFailed
    case closeTapped
  }

  @Dependency(\.folderAccess) var folderAccess
  @Dependency(\.dismiss) var dismiss

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .appeared:
        state.folders = folderAccess.folders()
        return .none

      case let .modeSelected(mode):
        state.mode = mode
        state.problem = nil
        return .none

      case let .allowTapped(kind):
        state.problem = nil
        return .run { [folderAccess] send in
          await send(.chose(try await folderAccess.choose(kind)))
        } catch: { error, send in
          ModuleLog.app.failure("Access to a folder couldn't be saved", error)
          await send(.chooseFailed)
        }

      case let .revokeTapped(kind):
        folderAccess.revoke(kind)
        state.folders = folderAccess.folders()
        return .none

      case let .chose(result):
        if result == .wrongFolder {
          state.problem = String(localized: .accessFolderErrorOtherFolder)
        }
        state.folders = folderAccess.folders()
        return .none

      case .chooseFailed:
        state.problem = String(localized: .accessFolderErrorNotSaved)
        return .none

      case .closeTapped:
        return .run { [dismiss] _ in await dismiss() }
      }
    }
  }
}
