import AutomationKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

struct AutomationSettingsView: View {
  let store: StoreOf<AutomationFeature>

  var body: some View {
    Form {
      Section(.settingsAutomationCleanupTitle) {
        Toggle(isOn: Binding(get: { store.policy.isEnabled }, set: { store.send(.enabledToggled($0)) })) {
          Text(.settingsAutomationCleanupToggle)
          Text(.settingsAutomationCleanupToggleDetail)
        }
        LabeledContent(.settingsAutomationStatusLabel) { Text(status) }
        if store.needsApproval {
          Text(.settingsAutomationApprovalDetail)
            .detailStyle()
          Button(.settingsAutomationApprovalButton) { store.send(.openLoginItemsTapped) }
        }
        if let problem = store.problem {
          Label(problem, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(Palette.review)
        }
      }
      Section(.settingsAutomationScheduleTitle) {
        Picker(
          .settingsAutomationScheduleDaysLabel,
          selection: Binding(get: { store.policy.frequency }, set: { store.send(.frequencySelected($0)) })
        ) {
          ForEach(AutomationPolicy.Frequency.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Picker(
          .settingsAutomationScheduleTimeLabel,
          selection: Binding(get: { store.policy.hour }, set: { store.send(.hourSelected($0)) })
        ) {
          ForEach(AutomationPolicy.hours, id: \.self) { Text(AutomationPolicy.time($0)).tag($0) }
        }
      }
      .disabled(!store.policy.isEnabled)
      Section {
        ForEach(AutomationPolicy.Category.allCases) { category in
          row(category)
        }
        .disabled(!store.policy.isEnabled)
        Text(store.policy.summary(runsCommands: store.runsCommands))
      } header: {
        Text(.settingsAutomationCategoriesTitle)
      } footer: {
        Text(.settingsAutomationCategoriesFooter)
          .detailStyle()
      }
    }
    .formStyle(.grouped)
    .onAppear { store.send(.onAppear) }
    // The approval is given outside the app.
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      store.send(.onAppear)
    }
  }

  private var status: String {
    guard store.policy.isEnabled else { return String(localized: .settingsAutomationStatusOff) }
    return store.needsApproval
      ? String(localized: .settingsAutomationStatusWaitingForApproval)
      : String(localized: .settingsAutomationStatusOn)
  }

  private func row(_ category: AutomationPolicy.Category) -> some View {
    let limit = store.policy[category]
    return HStack(spacing: Spacing.medium) {
      // Its own column, so that the boxes and the names line up. VoiceOver still
      // reads the name with the box.
      Toggle(
        isOn: Binding(
          get: { limit.isOn },
          set: { store.send(.limitChanged(category, .init(isOn: $0, overGB: limit.overGB))) }
        )
      ) {
        Text(category.title)
      }
      .toggleStyle(.checkbox)
      .labelsHidden()
      VStack(alignment: .leading) {
        Text(category.title)
        Text(category.detail)
          .detailStyle()
      }
      Spacer()
      Picker(
        .settingsAutomationCategoriesSizeLabel,
        selection: Binding(
          get: { limit.overGB },
          set: { store.send(.limitChanged(category, .init(isOn: limit.isOn, overGB: $0))) }
        )
      ) {
        ForEach(category.thresholds, id: \.self) { Text(.settingsAutomationCategoriesSizeOver(limit: $0)).tag($0) }
      }
      .labelsHidden()
      .fixedSize()
    }
  }
}
