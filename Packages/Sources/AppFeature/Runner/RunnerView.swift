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
    Section("Runner") {
      if let runner = store.runner {
        LabeledContent(runner.name, value: store.isInJob ? String(localized: """
          Running a job
          """) : String(localized: """
          Idle
          """))
        Text(runner.folder.path(percentEncoded: false)).detailStyle()
        if store.isInJob {
          Text("Nothing is cleaned while a job runs.").detailStyle()
        }
        size("Checkouts and build output", store.usage?.work)
        size("Installed tools", store.usage?.tools)
        size("Logs", store.usage?.logs)
      } else {
        Text("No runner found. A running one is found on its own; otherwise, pick its folder.")
          .detailStyle()
      }
      if store.problem == .notARunner {
        Text("That folder has no configured runner.").detailStyle()
      }
      HStack {
        Button("Choose Runner Folder…") { isPicking = true }
        if !store.pickedFolder.isEmpty {
          Button("Forget Folder") { store.send(.forgetFolderTapped) }
        }
        Spacer()
        Button("Check Again") { store.send(.refreshTapped) }
      }
    }
  }

  private func size(_ title: LocalizedStringKey, _ bytes: Int64?) -> some View {
    LabeledContent(title) {
      Text(bytes?.formatted(.byteCount(style: .file)) ?? String(localized: "Measuring…")).monospacedDigit()
    }
  }

  private var hooks: some View {
    Section("Job hooks") {
      Text("""
        Your runner calls two scripts before and after each job. They only leave a note, for a history \
        of jobs. They don't clean anything or make jobs fail.
        """)
        .detailStyle()
      if store.isSandboxed {
        step("1. Create the scripts: run this in Terminal", JobHooks.standard.setupCommand)
        if store.needsHomeFolder {
          Text("Allow your home folder in Settings so Vassoura can read the job notes.").detailStyle()
        }
      } else {
        step("1. Create the scripts", JobHooks.standard.scripts.path(percentEncoded: false))
        HStack {
          Button(store.hooksAreCreated ? "Create Scripts Again" : "Create Scripts") {
            store.send(.createScriptsTapped)
          }
          if store.problem == .scriptsNotCreated {
            Text("The scripts couldn't be created.").detailStyle()
          }
        }
      }
      step("2. Add these lines to the runner's .env file", JobHooks.standard.environment)
      step("3. Restart the runner, in its folder", "./svc.sh stop\n./svc.sh start")
    }
  }

  private func step(_ title: LocalizedStringKey, _ code: String) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(title).font(Typography.rowTitle)
      HStack(alignment: .top) {
        Text(code).font(Typography.command).textSelection(.enabled)
        Spacer()
        Button("Copy") { store.send(.copyTapped(code)) }
      }
    }
  }

  private var history: some View {
    Section("Jobs by repository") {
      if store.repositories.isEmpty {
        Text("Waiting for the first job. Run one to confirm.").detailStyle()
      }
      ForEach(store.repositories) { item in
        LabeledContent(item.repository) {
          Text("\(item.count) · \(item.lastStartedAt.formatted(RelativeDate.style))")
        }
      }
    }
  }
}
