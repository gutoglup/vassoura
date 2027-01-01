import ClassifierKit
import ComposableArchitecture
import DesignSystem
import FolderAccessKit
import SwiftUI

/// A tab of Settings given by the app target: the direct download adds its updates.
public struct SettingsExtraTab {
  let title: String
  let systemImage: String
  let content: AnyView

  public init(_ title: String, systemImage: String, @ViewBuilder content: () -> some View) {
    self.title = title
    self.systemImage = systemImage
    self.content = AnyView(content())
  }
}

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

  private let extraTab: SettingsExtraTab?

  public init(extraTab: SettingsExtraTab? = nil) {
    self.extraTab = extraTab
  }

  public var body: some View {
    TabView {
      Tab(.settingsGeneralTab, systemImage: "gearshape") {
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
      Tab(.settingsAiTab, systemImage: "sparkle") {
        AISettingsView(store: store)
      }
      Tab(.settingsAutomationTab, systemImage: "clock") {
        AutomationSettingsView(store: automation)
      }
      if let extraTab {
        Tab(extraTab.title, systemImage: extraTab.systemImage) {
          extraTab.content
        }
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
      KeptFoldersSection()
      Section(.settingsGeneralAdvancedTitle) {
        Text(.settingsGeneralAdvancedRunnerDetail)
          .detailStyle()
        Button(.settingsGeneralAdvancedRunnerButton) { openWindow(id: RunnerRootView.windowID) }
      }
    }
    .formStyle(.grouped)
  }

  private var notifications: some View {
    Section(.settingsGeneralNotificationsTitle) {
      Picker(.settingsGeneralNotificationsLowSpaceLabel, selection: Binding($limitGB)) {
        ForEach(MenuBarFeature.limits, id: \.self) { limit in
          Text(
            limit == 0
              ? .settingsGeneralNotificationsLowSpaceOff : .settingsGeneralNotificationsLowSpaceBelow(limit: limit)
          )
          .tag(limit)
        }
      }
      Text(.settingsGeneralNotificationsLowSpaceDetail)
        .detailStyle()
      if Stores.menuBar.notificationsDenied {
        Text(.settingsGeneralNotificationsDenied)
          .detailStyle()
      }
      Toggle(.settingsGeneralNotificationsWeeklyReportToggle, isOn: Binding($isReportOn))
      Button(.settingsGeneralNotificationsWeeklyReportButton) { openWindow(id: WeeklyReportRootView.windowID) }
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
          String(localized: .settingsAiHeaderTitle),
          subtitle: String(localized: .settingsAiHeaderSubtitle)
        )
      }
      Section(.settingsAiProviderTitle) {
        Picker(.settingsAiProviderTitle, selection: provider) {
          option(
            .off, String(localized: .settingsAiProviderOffAbout), String(localized: .settingsAiProviderOffLocation),
            "nosign"
          )
          if store.isAppleAvailable || store.settings.provider == .apple {
            option(
              .apple, String(localized: .settingsAiProviderAppleAbout),
              String(localized: .settingsAiProviderAppleLocation), "laptopcomputer"
            )
          }
          option(
            .openAICompatible, String(localized: .settingsAiProviderOpenAICompatibleAbout),
            String(localized: .settingsAiProviderOpenAICompatibleLocation), "arrow.up.forward.square"
          )
          option(
            .anthropic, String(localized: .settingsAiProviderAnthropicAbout),
            String(localized: .settingsAiProviderAnthropicLocation), "arrow.up.forward.square"
          )
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
      }
      if store.settings.provider == .openAICompatible { server }
      if store.settings.provider == .anthropic { anthropic }
      if store.settings.provider == .openAICompatible || store.settings.provider == .anthropic { usage }
      Section(.settingsAiPrivacyTitle) {
        Text(privacyRequest)
        .detailStyle()
        Button(.settingsAiPrivacySentLogButton) { openWindow(id: SentLogRootView.windowID) }
      }
    }
    .formStyle(.grouped)
    .onAppear { store.send(.onAppear) }
    .confirmationDialog(.settingsAiApiKeyRemoveConfirmationTitle, isPresented: $isRemovingKey) {
      Button(.settingsAiApiKeyRemoveButton, role: .destructive) { store.send(.removeKeyTapped) }
    } message: {
      Text(.settingsAiApiKeyRemoveConfirmationMessage)
    }
  }

  private var server: some View {
    Section(.settingsAiConnectionTitle) {
      Picker(
        .settingsAiConnectionServiceLabel,
        selection: Binding(get: { store.service }, set: { store.send(.serviceSelected($0)) })
      ) {
        ForEach(ServicePreset.allCases, id: \.self) { Text($0.title).tag($0) }
      }
      TextField(
        .settingsAiConnectionBaseURLLabel,
        text: Binding(get: { store.settings.address }, set: { store.send(.addressChanged($0)) })
      )
      Text(addressNote)
        .detailStyle()
      HStack {
        TextField(.settingsAiConnectionModelLabel, text: model(store.settings.model))
        if !store.models.isEmpty {
          Menu(.settingsAiConnectionModelChooseButton) {
            ForEach(store.models, id: \.self) { name in
              Button(name) { store.send(.modelChanged(name)) }
            }
          }
          .fixedSize()
        }
      }
      keyRows(
        String(localized: .settingsAiApiKeyOptionalLabel),
        empty: String(localized: .settingsAiApiKeyOptionalPlaceholder)
      )
      if store.hasKey, !store.settings.isKeyForThisAddress {
        Text(.settingsAiApiKeyOtherAddress)
          .detailStyle()
      }
      testRows(canTest: store.settings.server != nil)
    }
  }

  private var anthropic: some View {
    Section(.settingsAiConnectionTitle) {
      TextField(.settingsAiConnectionModelLabel, text: model(store.settings.claudeModel))
      keyRows(String(localized: .settingsAiApiKeyLabel), empty: String(localized: .settingsAiApiKeyPlaceholder))
      testRows(canTest: !store.settings.claudeModel.isEmpty && (store.hasKey || !store.keyText.isEmpty))
    }
  }

  private var privacyRequest: AttributedString {
    var line = AttributedString(localized: .settingsAiPrivacyRequestLabel)
    line.inlinePresentationIntent = .stronglyEmphasized
    return line + AttributedString(" ") + AttributedString(localized: .settingsAiPrivacyRequestDetail)
  }

  private var usage: some View {
    Section(.settingsAiUsageTitle) {
      Stepper(
        .settingsAiUsageRequestsPerScan(count: store.settings.requestsPerScan),
        value: Binding(get: { store.settings.requestsPerScan }, set: { store.send(.limitChanged($0)) }),
        in: 1...200
      )
      Text(.settingsAiUsageDetail)
        .detailStyle()
      if store.settings.provider == .anthropic {
        Text(.settingsAiUsageBillingAnthropic)
          .detailStyle()
      } else {
        Text(.settingsAiUsageBillingOther)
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
    let prompt = Text(store.hasKey ? String(localized: .settingsAiApiKeySaved) : empty)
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
      .accessibilityLabel(isKeyShown ? .settingsAiApiKeyHide : .settingsAiApiKeyShow)
    }
    HStack {
      Button(.settingsAiApiKeySaveButton) { store.send(.saveKeyTapped) }
        .disabled(store.keyText.isEmpty)
      if store.hasKey {
        Button(.settingsAiApiKeyRemoveButton) { isRemovingKey = true }
      }
      if !store.keyText.isEmpty {
        Text(.settingsAiApiKeyUnsaved)
          .detailStyle()
      }
    }
  }

  @ViewBuilder
  private func testRows(canTest: Bool) -> some View {
    HStack {
      Button(.settingsAiConnectionTestButton) { store.send(.testTapped) }
        .disabled(!canTest || store.test == .testing)
      Text(.settingsAiConnectionTestDetail)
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
      Label(.settingsAiConnectionTestWorks, systemImage: "checkmark.circle.fill")
        .foregroundStyle(Palette.canSweep)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(Palette.review)
    }
  }

  private var addressNote: String {
    switch store.settings.server?.destination {
    case .thisMac: String(localized: .settingsAiConnectionAddressThisMac)
    case .otherComputer: String(localized: .settingsAiConnectionAddressOtherComputer)
    case nil: String(localized: .settingsAiConnectionAddressIncomplete)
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
    case .custom: String(localized: .settingsAiConnectionServiceCustom)
    }
  }
}
