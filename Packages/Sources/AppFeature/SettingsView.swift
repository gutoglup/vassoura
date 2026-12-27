import ClassifierKit
import ComposableArchitecture
import DesignSystem
import FolderAccessKit
import SwiftUI

/// The Settings window. The app target only needs to put it in a `Settings` scene.
public struct SettingsRootView: View {
  @State private var store = Store(initialState: AISettingsFeature.State()) {
    AISettingsFeature()
  }

  @State private var automation = Store(initialState: AutomationFeature.State()) {
    AutomationFeature()
  }

  @State private var access = Store(initialState: FolderAccessFeature.State()) {
    FolderAccessFeature()
  }
  @Dependency(\.folderAccess) private var folderAccess

  public init() {}

  public var body: some View {
    TabView {
      Tab("General", systemImage: "gearshape") {
        VStack(spacing: 0) {
          if folderAccess.isSandboxed() {
            FolderAccessView(store: access, isSheet: false)
          } else {
            ContentUnavailableView("Nothing to set yet", systemImage: "gearshape")
          }
          Text(Edition.current(isSandboxed: folderAccess.isSandboxed()).title)
            .detailStyle()
            .padding(Spacing.large)
        }
      }
      Tab("AI", systemImage: "sparkle") {
        AISettingsView(store: store)
      }
      Tab("Automation", systemImage: "clock") {
        AutomationSettingsView(store: automation)
      }
    }
    .frame(width: 640, height: 680)
  }
}

/// The alerts part of Automation: for now, the limit the menu bar warns below.
struct AlertSettingsView: View {
  @Environment(\.openWindow) private var openWindow
  @Shared(.appStorage("lowSpaceLimitGB")) private var limitGB = 20
  @Shared(.appStorage("weeklyReport")) private var isReportOn = true

  var body: some View {
    Section("Alerts") {
      Picker("Low disk space", selection: Binding($limitGB)) {
        ForEach(MenuBarFeature.limits, id: \.self) { limit in
          Text(limit == 0 ? "Off" : "Below \(limit) GB").tag(limit)
        }
      }
      Text("Below the limit, the menu bar shows a warning and a notification is sent.")
        .detailStyle()
      if Stores.menuBar.notificationsDenied {
        Text("Notifications are off for Vassoura. Allow them in System Settings, Notifications.")
          .detailStyle()
      }
    }
    Section("Weekly report") {
      Toggle("Notify me once a week of what was cleaned automatically", isOn: Binding($isReportOn))
      Button("Show Report…") { openWindow(id: WeeklyReportRootView.windowID) }
    }
    Section("Self-hosted runner") {
      Text("For a Mac that runs GitHub Actions jobs: what the runner takes up, and a history of jobs.")
        .detailStyle()
      Button("GitHub Actions Runner…") { openWindow(id: RunnerRootView.windowID) }
    }
  }
}

struct AISettingsView: View {
  let store: StoreOf<AISettingsFeature>
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Form {
      Section {
        Heading(
          String(localized: "Explain folders no rule recognizes"),
          subtitle: String(localized: """
            Optional. AI only guesses who owns a folder and what it's for. It never selects or \
            removes anything.
            """)
        )
      }
      Section {
        Picker("Provider", selection: provider) {
          option(.off, String(localized: """
            Unrecognized folders stay marked Review.
            """), String(localized: """
            Nothing is sent
            """), "nosign")
          if store.isAppleAvailable || store.settings.provider == .apple {
            option(.apple, String(localized: """
              Built into macOS. Works offline, with no account.
              """), String(localized: """
              Stays on this Mac
              """), "laptopcomputer")
          }
          option(
            .openAICompatible, String(localized: "Ollama or LM Studio on this Mac, OpenAI, or your own."),
            String(localized: "Depends on the server"), "arrow.up.forward.square"
          )
          option(.anthropic, String(localized: """
            Claude, with your own API key.
            """), String(localized: """
            Leaves this Mac
            """), "arrow.up.forward.square")
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
      }
      if store.settings.provider == .openAICompatible { server }
      if store.settings.provider == .anthropic { anthropic }
      Section {
        Text(
          """
          \(Text("What a request holds:").bold()) the folder's path with ~, its largest subfolder names, file \
          count, common extensions, size and dates. Never what's inside your files. Protected folders are never \
          included.
          """
        )
        .detailStyle()
        Button("What Was Sent…") { openWindow(id: SentLogRootView.windowID) }
      }
    }
    .formStyle(.grouped)
    .onAppear { store.send(.onAppear) }
  }

  private var server: some View {
    Section {
      TextField("Base URL", text: Binding(get: { store.settings.address }, set: { store.send(.addressChanged($0)) }))
      Text(addressNote)
        .detailStyle()
      TextField("Model", text: Binding(get: { store.settings.model }, set: { store.send(.modelChanged($0)) }))
      keyRow(
        String(localized: "API key, optional"), empty: String(localized: "Most local servers don't need one"),
        canTest: store.settings.server != nil
      )
      if store.hasKey, !store.settings.isKeyForThisAddress {
        Text("The saved key was typed for another address, so it isn't sent. Type a key for this one.")
          .detailStyle()
      }
      testResult
      requestLimit
    }
  }

  private var anthropic: some View {
    Section {
      TextField(
        "Model",
        text: Binding(get: { store.settings.claudeModel }, set: { store.send(.modelChanged($0)) })
      )
      keyRow(
        String(localized: "API key"), empty: String(localized: "Paste your key"),
        canTest: !store.settings.claudeModel.isEmpty && (store.hasKey || !store.keyText.isEmpty)
      )
      testResult
      requestLimit
      Text("Each request is billed to your Anthropic account.")
        .detailStyle()
    }
  }

  private func keyRow(_ title: String, empty: String, canTest: Bool) -> some View {
    HStack {
      SecureField(
        title,
        text: Binding(get: { store.keyText }, set: { store.send(.keyTextChanged($0)) }),
        prompt: Text(store.hasKey ? String(localized: "Saved in your Keychain") : empty)
      )
      Button("Test") { store.send(.testTapped) }
        .disabled(!canTest || store.test == .testing)
      if store.hasKey {
        Button("Remove Key") { store.send(.removeKeyTapped) }
      }
    }
  }

  @ViewBuilder
  private var requestLimit: some View {
    Stepper(
      "Requests per scan: \(store.settings.requestsPerScan)",
      value: Binding(get: { store.settings.requestsPerScan }, set: { store.send(.limitChanged($0)) }),
      in: 1...200
    )
    Text("Vassoura stops asking after this many folders in one scan.")
      .detailStyle()
  }

  @ViewBuilder
  private var testResult: some View {
    switch store.test {
    case nil: EmptyView()
    case .testing: ProgressView().controlSize(.small)
    case .works:
      Label("It works. The server answered.", systemImage: "checkmark.circle.fill")
        .foregroundStyle(Palette.canSweep)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(Palette.review)
    }
  }

  private var addressNote: String {
    switch store.settings.server?.destination {
    case .thisMac: String(localized: "This address is on this Mac, so nothing leaves it.")
    case .otherComputer: String(localized: "This address is not on this Mac, so requests leave it.")
    case nil: String(localized: "Type the address up to the version, such as http://localhost:11434/v1, and a model.")
    }
  }

  private var provider: Binding<AISettings.Provider> {
    Binding(get: { store.settings.provider }, set: { store.send(.providerSelected($0)) })
  }

  private func option(
    _ value: AISettings.Provider, _ about: String, _ location: String, _ symbol: String
  ) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text(value.title)
          .font(Typography.rowTitle)
        Text(about)
          .detailStyle()
      }
      Spacer(minLength: Spacing.large)
      Label(location, systemImage: symbol)
        .detailStyle()
    }
    .frame(width: 540)
    .tag(value)
  }
}
