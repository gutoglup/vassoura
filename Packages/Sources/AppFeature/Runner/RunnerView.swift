import ComposableArchitecture
import DesignSystem
import RunnerKit
import SwiftUI

/// The "GitHub Actions Runner" window.
public struct RunnerRootView: View {
  public static let windowID = "runner"

  @State private var store = Store(initialState: RunnerFeature.State()) {
    RunnerFeature()
  }

  public init() {}

  public var body: some View {
    RunnerView(store: store)
      .frame(minWidth: 620, minHeight: 560)
      .onAppear { store.send(.appeared) }
  }
}

struct RunnerView: View {
  let store: StoreOf<RunnerFeature>
  @State private var isPicking = false

  var body: some View {
    Form {
      status
      if store.runner != nil {
        hooks
        history
      }
    }
    .formStyle(.grouped)
    .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
      if case .success(let folder) = result { store.send(.folderPicked(folder)) }
    }
    .fileDialogBrowserOptions(.includeHiddenFiles)
  }

  @ViewBuilder private var status: some View {
    Section(.runnerTitle) {
      if let runner = store.runner {
        let status: LocalizedStringResource = store.isInJob ? .runnerStatusBusy : .runnerStatusIdle
        LabeledContent(runner.name, value: String(localized: status))
        Text(runner.folder.path(percentEncoded: false)).detailStyle()
        if store.isInJob {
          Text(.runnerStatusBusyDetail).detailStyle()
        }
        size(.runnerSizeWork, store.usage?.work)
        size(.runnerSizeTools, store.usage?.tools)
        size(.runnerSizeLogs, store.usage?.logs)
      } else {
        Text(.runnerEmptyDetail)
          .detailStyle()
      }
      if store.problem == .notARunner {
        Text(.runnerFolderErrorNotRunner).detailStyle()
      }
      HStack {
        Button(.runnerFolderChooseButton) { isPicking = true }
        if !store.pickedFolder.isEmpty {
          Button(.runnerFolderForgetButton) { store.send(.forgetFolderTapped) }
        }
        Spacer()
        Button(.runnerRefreshButton) { store.send(.refreshTapped) }
      }
    }
  }

  private func size(_ title: LocalizedStringResource, _ bytes: Int64?) -> some View {
    LabeledContent {
      Text(bytes?.formatted(.byteCount(style: .file)) ?? String(localized: .runnerSizeMeasuring)).monospacedDigit()
    } label: {
      Text(title)
    }
  }

  private var hooks: some View {
    Section(.runnerHooksTitle) {
      Text(.runnerHooksDetail)
        .detailStyle()
      if store.isSandboxed {
        step(.runnerHooksStepCreateTerminal, JobHooks.standard.setupCommand)
        if store.needsHomeFolder {
          Text(.runnerHooksAccessDetail).detailStyle()
        }
      } else {
        step(.runnerHooksStepCreateTitle, JobHooks.standard.scripts.path(percentEncoded: false))
        HStack {
          Button(store.hooksAreCreated ? .runnerHooksCreateAgainButton : .runnerHooksCreateButton) {
            store.send(.createScriptsTapped)
          }
          if store.problem == .scriptsNotCreated {
            Text(.runnerHooksError).detailStyle()
          }
        }
      }
      step(.runnerHooksStepEnvironment, JobHooks.standard.environment)
      step(.runnerHooksStepRestart, "./svc.sh stop\n./svc.sh start")
    }
  }

  private func step(_ title: LocalizedStringResource, _ code: String) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(title).font(Typography.rowTitle)
      CommandLine(code) { store.send(.copyTapped(code)) }
    }
  }

  private var history: some View {
    Section(.runnerJobsTitle) {
      if store.repositories.isEmpty {
        Text(.runnerJobsWaiting).detailStyle()
      }
      ForEach(store.repositories) { item in
        LabeledContent(item.repository) {
          Text(.runnerJobsRepositorySummary(count: item.count, date: item.lastStartedAt.formatted(RelativeDate.style)))
        }
      }
    }
  }
}
