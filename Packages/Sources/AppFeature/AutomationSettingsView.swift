import AutomationKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

struct AutomationSettingsView: View {
  let store: StoreOf<AutomationFeature>

  var body: some View {
    Form {
      Section {
        Toggle(isOn: Binding(get: { store.policy.isEnabled }, set: { store.send(.enabledToggled($0)) })) {
          Text("Clean automatically")
          Text("Low-risk rules only. Off until you turn it on.")
        }
        if store.needsApproval {
          Text("Allow Vassoura in System Settings, General, Login Items, so it can run at night.")
            .detailStyle()
        }
        if let problem = store.problem {
          Label(problem, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(Palette.review)
        }
      }
      Section("What will happen") {
        Text(store.policy.summary(runsCommands: store.runsCommands))
      }
      Section("Schedule") {
        LabeledContent("When") {
          Picker(
            "Days",
            selection: Binding(get: { store.policy.frequency }, set: { store.send(.frequencySelected($0)) })
          ) {
            ForEach(AutomationPolicy.Frequency.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          .labelsHidden()
          Picker("Time", selection: Binding(get: { store.policy.hour }, set: { store.send(.hourSelected($0)) })) {
            ForEach(AutomationPolicy.hours, id: \.self) { Text("\($0):00 AM").tag($0) }
          }
          .labelsHidden()
        }
      }
      .disabled(!store.policy.isEnabled)
      Section {
        ForEach(AutomationPolicy.Category.allCases) { category in
          row(category)
        }
      } header: {
        Text("Rules it may use, and when")
      } footer: {
        Text("Simulators, archives, node_modules and anything marked Review can't be automated.")
          .detailStyle()
      }
      .disabled(!store.policy.isEnabled)
      AlertSettingsView()
    }
    .formStyle(.grouped)
    .onAppear { store.send(.onAppear) }
  }

  private func row(_ category: AutomationPolicy.Category) -> some View {
    let limit = store.policy[category]
    return HStack {
      Toggle(
        isOn: Binding(
          get: { limit.isOn },
          set: { store.send(.limitChanged(category, .init(isOn: $0, overGB: limit.overGB))) }
        )
      ) {
        Text(category.title)
        Text(category.detail)
      }
      .toggleStyle(.checkbox)
      Spacer()
      Picker(
        "Size",
        selection: Binding(
          get: { limit.overGB },
          set: { store.send(.limitChanged(category, .init(isOn: limit.isOn, overGB: $0))) }
        )
      ) {
        ForEach(category.thresholds, id: \.self) { Text("Over \($0) GB").tag($0) }
      }
      .labelsHidden()
      .fixedSize()
    }
  }
}
