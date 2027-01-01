import Dependencies
import DependenciesMacros
import Foundation
import LogKit
import UserNotifications

/// What the person did with the alert.
public enum AlertResponse: Equatable, Sendable {
  case open
  case remindLater
  case openReport
}

public struct LowSpaceAlert: Equatable, Sendable {
  public var freeBytes: Int64
  public var limitGB: Int
  /// `nil` until something has looked for what can be swept.
  public var sweepableBytes: Int64?
  /// The folder that grew most, when that is known and recent. Named by its
  /// folder only: growth is not attributed to anyone.
  public var cause: Cause?

  public init(freeBytes: Int64, limitGB: Int, sweepableBytes: Int64? = nil, cause: Cause? = nil) {
    self.freeBytes = freeBytes
    self.limitGB = limitGB
    self.sweepableBytes = sweepableBytes
    self.cause = cause
  }

  public struct Cause: Equatable, Sendable {
    public let folderName: String
    public let grownBytes: Int64
    /// The day the growth is compared with.
    public let since: Date

    public init(folderName: String, grownBytes: Int64, since: Date) {
      self.folderName = folderName
      self.grownBytes = grownBytes
      self.since = since
    }
  }

  public static let title = String(localized: .alertLowSpaceTitle)

  public var body: String {
    let free = freeBytes.formatted(.byteCount(style: .file))
    var text = String(localized: .alertLowSpaceBody(free: free, limit: limitGB))
    if let sweepableBytes, sweepableBytes > 0 {
      let sweepable = sweepableBytes.formatted(.byteCount(style: .file))
      text += " " + String(localized: .alertLowSpaceSweepable(size: sweepable))
    }
    if let cause {
      let grown = cause.grownBytes.formatted(.byteCount(style: .file))
      let date = cause.since.formatted(date: .abbreviated, time: .omitted)
      text += " " + String(localized: .alertLowSpaceCause(folder: cause.folderName, size: grown, date: date))
    }
    return text
  }
}

/// Notifications in Notification Center.
@DependencyClient
public struct AlertClient: Sendable {
  /// Asks for permission the first time. False if the person doesn't allow it.
  public var post: @Sendable (_ alert: LowSpaceAlert) async -> Bool = { _ in false }
  /// The weekly report is ready. Same rules as `post`.
  public var postReport: @Sendable (_ body: String) async -> Bool = { _ in false }
  public var responses: @Sendable () -> AsyncStream<AlertResponse> = { AsyncStream { $0.finish() } }
}

extension AlertClient: DependencyKey {
  public static var liveValue: Self {
    Self(
      post: { await NotificationCenterDelegate.shared.post($0) },
      postReport: { await NotificationCenterDelegate.shared.postReport($0) },
      responses: { NotificationCenterDelegate.shared.responses() }
    )
  }

  public static let previewValue = Self(
    post: { _ in false }, postReport: { _ in false }, responses: { AsyncStream { $0.finish() } }
  )

  public static let testValue = Self()
}

extension DependencyValues {
  public var alerts: AlertClient {
    get { self[AlertClient.self] }
    set { self[AlertClient.self] = newValue }
  }
}

final class NotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
  static let shared = NotificationCenterDelegate()

  private static let category = "low-space"
  private static let openAction = "open"
  private static let laterAction = "remind-later"
  static let report = "weekly-report"

  private let answers = AlertResponses()

  func responses() -> AsyncStream<AlertResponse> {
    UNUserNotificationCenter.current().delegate = self
    return answers.stream()
  }

  func post(_ alert: LowSpaceAlert) async -> Bool {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    center.setNotificationCategories([
      UNNotificationCategory(
        identifier: Self.category,
        actions: [
          UNNotificationAction(
            identifier: Self.openAction, title: String(localized: .alertLowSpaceOpenButton), options: [.foreground]
          ),
          UNNotificationAction(identifier: Self.laterAction, title: String(localized: .alertLowSpaceRemindLaterButton)),
        ],
        intentIdentifiers: []
      ),
    ])
    guard await isAllowed(center) else { return false }
    let content = UNMutableNotificationContent()
    content.title = LowSpaceAlert.title
    content.body = alert.body
    content.categoryIdentifier = Self.category
    let request = UNNotificationRequest(identifier: Self.category, content: content, trigger: nil)
    return await add(request, to: center)
  }

  func postReport(_ body: String) async -> Bool {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    guard await isAllowed(center) else { return false }
    let content = UNMutableNotificationContent()
    content.title = String(localized: .alertWeeklyReportTitle)
    content.body = body
    let request = UNNotificationRequest(identifier: Self.report, content: content, trigger: nil)
    return await add(request, to: center)
  }

  /// False when the person said no, or the system couldn't ask.
  private func isAllowed(_ center: UNUserNotificationCenter) async -> Bool {
    do {
      return try await center.requestAuthorization(options: [.alert, .sound])
    } catch {
      ModuleLog.alerts.failure("Permission for notifications couldn't be asked", error)
      return false
    }
  }

  private func add(_ request: UNNotificationRequest, to center: UNUserNotificationCenter) async -> Bool {
    do {
      try await center.add(request)
      return true
    } catch {
      ModuleLog.alerts.failure("A notification couldn't be posted", error)
      return false
    }
  }

  /// What an action of the notification means. Dismissing it means nothing.
  static func response(to action: String) -> AlertResponse? {
    switch action {
    case openAction, UNNotificationDefaultActionIdentifier: .open
    case laterAction: .remindLater
    default: nil
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    var answer = Self.response(to: response.actionIdentifier)
    if answer == .open, response.notification.request.identifier == Self.report { answer = .openReport }
    if let answer { answers.send(answer) }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .sound]
  }
}
