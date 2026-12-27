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
          // Only the sandboxed edition has folders to choose.
          if folderAccess.isSandboxed() {
            FolderAccessView(store: access, isSheet: false)
              .frame(height: 360)
          }
          GeneralSettingsView()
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

/// Notifications, and what few people need.
struct GeneralSettingsView: View {
  @Environment(\.openWindow) private var openWindow
  @Shared(.appStorage("lowSpaceLimitGB")) private var limitGB = 20
  @Shared(.appStorage("weeklyReport")) private var isReportOn = true

  var body: some View {
    Form {
      notifications
      Section("Advanced") {
        Text("For a Mac that runs GitHub Actions jobs: what the runner takes up, and a history of jobs.")
          .detailStyle()
        Button("GitHub Actions Runner…") { openWindow(id: RunnerRootView.windowID) }
      }
    }
    .formStyle(.grouped)
  }

  private var notifications: some View {
    Section("Notifications") {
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
      Toggle("Notify me once a week of what was cleaned automatically", isOn: Binding($isReportOn))
      Button("Show Report…") { openWindow(id: WeeklyReportRootView.windowID) }
    }
  }
}

struct AISettingsView: View {
  let store: StoreOf<AISettingsFeature>
  @Environment(\.openWindow) private var openWindow
  @State private var isKeyShown = false
  @State private var isRemovingKey = false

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
      Section("Provider") {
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
      if store.settings.provider == .openAICompatible || store.settings.provider == .anthropic { usage }
      Section("Privacy") {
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
    .confirmationDialog("Remove the saved key?", isPresented: $isRemovingKey) {
      Button("Remove Key", role: .destructive) { store.send(.removeKeyTapped) }
    } message: {
      Text("It is deleted from your Keychain.")
    }
  }

  private var server: some View {
    Section("Connection") {
      Picker("Service", selection: Binding(get: { store.service }, set: { store.send(.serviceSelected($0)) })) {
        ForEach(ServicePreset.allCases, id: \.self) { Text($0.title).tag($0) }
      }
      TextField("Base URL", text: Binding(get: { store.settings.address }, set: { store.send(.addressChanged($0)) }))
      Text(addressNote)
        .detailStyle()
      HStack {
        TextField("Model", text: model(store.settings.model))
        if !store.models.isEmpty {
          Menu("Choose") {
            ForEach(store.models, id: \.self) { name in
              Button(name) { store.send(.modelChanged(name)) }
            }
          }
          .fixedSize()
        }
      }
      keyRows(
        String(localized: "API key, optional"), empty: String(localized: "Most local servers don't need one")
      )
      if store.hasKey, !store.settings.isKeyForThisAddress {
        Text("The saved key was typed for another address, so it isn't sent. Type a key for this one.")
          .detailStyle()
      }
      testRows(canTest: store.settings.server != nil)
    }
  }

  private var anthropic: some View {
    Section("Connection") {
      TextField("Model", text: model(store.settings.claudeModel))
      keyRows(String(localized: "API key"), empty: String(localized: "Paste your key"))
      testRows(canTest: !store.settings.claudeModel.isEmpty && (store.hasKey || !store.keyText.isEmpty))
    }
  }

  private var usage: some View {
    Section("Usage") {
      Stepper(
        "Requests per scan: \(store.settings.requestsPerScan)",
        value: Binding(get: { store.settings.requestsPerScan }, set: { store.send(.limitChanged($0)) }),
        in: 1...200
      )
      Text("Vassoura stops asking after this many folders in one scan.")
        .detailStyle()
      if store.settings.provider == .anthropic {
        Text("Each request is billed to your Anthropic account.")
          .detailStyle()
      } else {
        Text("A paid service bills each request to your account.")
          .detailStyle()
      }
    }
  }

  private func model(_ name: String) -> Binding<String> {
    Binding(get: { name }, set: { store.send(.modelChanged($0)) })
  }

  @ViewBuilder
  private func keyRows(_ title: String, empty: String) -> some View {
    let text = Binding(get: { store.keyText }, set: { store.send(.keyTextChanged($0)) })
    let prompt = Text(store.hasKey ? String(localized: "Saved in your Keychain") : empty)
    HStack {
      Group {
        if isKeyShown {
          TextField(title, text: text, prompt: prompt)
        } else {
          SecureField(title, text: text, prompt: prompt)
        }
      }
      .onSubmit { store.send(.saveKeyTapped) }
      // Only what is being typed: a saved key is never read back to show it.
      Button {
        isKeyShown.toggle()
      } label: {
        Image(systemName: isKeyShown ? "eye.slash" : "eye")
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(isKeyShown ? "Hide the key" : "Show the key")
    }
    HStack {
      Button("Save Key") { store.send(.saveKeyTapped) }
        .disabled(store.keyText.isEmpty)
      if store.hasKey {
        Button("Remove Key") { isRemovingKey = true }
      }
      if !store.keyText.isEmpty {
        Text("Not saved yet.")
          .detailStyle()
      }
    }
  }

  @ViewBuilder
  private func testRows(canTest: Bool) -> some View {
    HStack {
      Button("Test Connection") { store.send(.testTapped) }
        .disabled(!canTest || store.test == .testing)
      Text("Sends nothing about your folders and costs nothing.")
        .detailStyle()
    }
    testResult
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

extension ServicePreset {
  var title: String {
    switch self {
    case .ollama: "Ollama"
    case .lmStudio: "LM Studio"
    case .openAI: "OpenAI"
    case .openRouter: "OpenRouter"
    case .custom: String(localized: "Custom")
    }
  }
}
