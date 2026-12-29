import Dependencies
import DependenciesMacros
import Foundation
import LogKit
import ServiceManagement

/// What the app and the launch agent both read.
public struct AutomationSettings: Codable, Equatable, Sendable {
  public var policy = AutomationPolicy()
  public var lastRun: Date?

  public init() {}
}

struct AutomationStore: Sendable {
  var load: @Sendable () -> AutomationSettings
  var save: @Sendable (AutomationSettings) throws -> Void

  static var live: Self {
    file(URL.applicationSupportDirectory.appending(path: "Vassoura/automation.json"))
  }

  /// A file that is missing or damaged reads as automation turned off.
  static func file(_ file: URL) -> Self {
    Self(
      load: {
        do {
          return try JSONDecoder().decode(AutomationSettings.self, from: Data(contentsOf: file))
        } catch {
          ModuleLog.automation.readFailure("The automation settings couldn't be read", error)
          return AutomationSettings()
        }
      },
      save: { settings in
        try FileManager.default.createDirectory(
          at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(settings).write(to: file, options: .atomic)
      }
    )
  }
}

public enum AgentStatus: Equatable, Sendable {
  case disabled
  case enabled
  /// Registered, but the person has to allow it in Login Items.
  case needsApproval
}

@DependencyClient
public struct AutomationClient: Sendable {
  public var policy: @Sendable () -> AutomationPolicy = { AutomationPolicy() }
  /// The scheduled cleanups that were recorded, oldest first.
  public var runs: @Sendable () -> [AutomationRun] = { [] }
  public var save: @Sendable (_ policy: AutomationPolicy) throws -> Void
  /// Registers or removes the launch agent.
  public var setAgent: @Sendable (_ isOn: Bool) async throws -> AgentStatus
  /// Where the person allows the agent.
  public var openLoginItems: @Sendable () async -> Void
}

extension AutomationClient: DependencyKey {
  private static let plist = "io.github.gutoglup.Vassoura.nightly.plist"

  public static var liveValue: Self {
    let store = AutomationStore.live
    return Self(
      policy: { store.load().policy },
      runs: { RunLog.live.load() },
      save: { policy in
        var settings = store.load()
        settings.policy = policy
        try store.save(settings)
      },
      setAgent: { isOn in
        let agent = SMAppService.agent(plistName: plist)
        if isOn {
          if agent.status != .enabled { try agent.register() }
        } else if agent.status != .notRegistered {
          try await agent.unregister()
        }
        switch agent.status {
        case .enabled: return .enabled
        case .requiresApproval: return .needsApproval
        default: return .disabled
        }
      },
      openLoginItems: { SMAppService.openSystemSettingsLoginItems() }
    )
  }

  public static let testValue = Self()
}

extension DependencyValues {
  public var automation: AutomationClient {
    get { self[AutomationClient.self] }
    set { self[AutomationClient.self] = newValue }
  }
}
