import Foundation

/// What may be cleaned without the person there. Off until they turn it on.
public struct AutomationPolicy: Codable, Equatable, Sendable {
  public enum Frequency: String, Codable, CaseIterable, Sendable {
    case everyNight
    case weeknights
    case saturdayNight

    public var title: String {
      switch self {
      case .everyNight: String(localized: "Every night")
      case .weeknights: String(localized: "Weeknights")
      case .saturdayNight: String(localized: "Saturday night")
      }
    }

    /// Whether a run in the small hours of `weekday` (1 is Sunday) belongs.
    func includes(weekday: Int) -> Bool {
      switch self {
      case .everyNight: true
      case .weeknights: (2...6).contains(weekday)
      case .saturdayNight: weekday == 1
      }
    }
  }

  /// The only things that can be automated. The list is fixed in code, so a
  /// change to the rules file can't widen it.
  public enum Category: String, Codable, CaseIterable, Identifiable, Sendable {
    case xcodeBuild
    case packageDownloads
    case runnerLogs

    public var id: Self { self }

    public var title: String {
      switch self {
      case .xcodeBuild: String(localized: "Xcode build output")
      case .packageDownloads: String(localized: "Package downloads")
      case .runnerLogs: String(localized: "Runner logs")
      }
    }

    public var detail: String {
      switch self {
      case .xcodeBuild: String(localized: "DerivedData and iOS DeviceSupport")
      case .packageDownloads: String(localized: "Homebrew, CocoaPods, Yarn, npm, pnpm and Gradle")
      case .runnerLogs: String(localized: "The _diag folder of GitHub Actions runners")
      }
    }

    var ruleIDs: Set<String> {
      switch self {
      case .xcodeBuild: ["xcode.derived-data", "xcode.device-support"]
      case .packageDownloads:
        ["homebrew.cache", "cocoapods.cache", "yarn.cache", "npm.cache", "pnpm.store", "gradle.cache"]
      case .runnerLogs: ["runner.diag"]
      }
    }

    /// Sizes to choose from, in GB.
    public var thresholds: [Int] {
      switch self {
      case .xcodeBuild: [20, 40, 80]
      case .packageDownloads: [5, 10, 20]
      case .runnerLogs: [1, 5, 10]
      }
    }

    var defaultThreshold: Int {
      switch self {
      case .xcodeBuild: 40
      case .packageDownloads: 10
      case .runnerLogs: 1
      }
    }
  }

  public struct Limit: Codable, Equatable, Sendable {
    public var isOn: Bool
    /// The category is cleaned only when it holds more than this.
    public var overGB: Int

    public init(isOn: Bool, overGB: Int) {
      self.isOn = isOn
      self.overGB = overGB
    }
  }

  public static let hours = [1, 3, 5]

  /// The hour as the person's Mac writes the time.
  public static func time(_ hour: Int) -> String {
    let date = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour)) ?? .now
    return date.formatted(date: .omitted, time: .shortened)
  }

  public var isEnabled = false
  public var frequency = Frequency.everyNight
  public var hour = 3
  private var limits: [String: Limit] = [:]

  public init() {}

  public subscript(category: Category) -> Limit {
    get { limits[category.rawValue] ?? Limit(isOn: true, overGB: category.defaultThreshold) }
    set { limits[category.rawValue] = newValue }
  }

  /// The policy in plain words. The sandboxed app can't run official commands.
  public func summary(runsCommands: Bool) -> String {
    guard isEnabled else {
      return String(localized: "Nothing. Vassoura cleans only when you do it yourself in Sweep.")
    }
    let parts = Category.allCases.filter { self[$0].isOn }.map { category in
      let name = switch category {
      case .xcodeBuild: String(localized: "Xcode build output")
      case .packageDownloads: String(localized: "package downloads")
      case .runnerLogs: String(localized: "runner logs")
      }
      return String(localized: "\(name) over \(self[category].overGB) GB")
    }
    guard let last = parts.last else { return String(localized: "Nothing: no rule is selected.") }
    let list = parts.count == 1
      ? last : String(localized: "\(parts.dropLast().joined(separator: ", ")) and \(last)")
    let when = switch frequency {
    case .everyNight: String(localized: "Every night")
    case .weeknights: String(localized: "On weeknights")
    case .saturdayNight: String(localized: "Every Saturday night")
    }
    let time = Self.time(hour)
    guard runsCommands else {
      return String(localized: """
        \(when) at \(time), Vassoura moves \(list) to the Trash, which frees space once you empty it. It \
        skips the night if a runner job is in progress, and skips any app that's open.
        """)
    }
    return String(localized: """
      \(when) at \(time), Vassoura cleans \(list). It runs the official command when there is one and moves \
      the rest to the Trash, which frees space once you empty it. It skips the night if a runner job is in progress, \
      and skips any app that's open.
      """)
  }

  /// How late a run may start, for a Mac that was asleep at the chosen time.
  static let tolerance: TimeInterval = 3 * 60 * 60

  /// When the next run is planned, or `nil` if there is none to announce.
  public func nextRun(after now: Date, calendar: Calendar) -> Date? {
    guard isEnabled, Category.allCases.contains(where: { self[$0].isOn }) else { return nil }
    return (0...7).lazy
      .compactMap { calendar.date(byAdding: .day, value: $0, to: now) }
      .compactMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
      .first { $0 > now && frequency.includes(weekday: calendar.component(.weekday, from: $0)) }
  }

  /// Whether a run should happen now.
  public func isDue(at now: Date, lastRun: Date?, calendar: Calendar) -> Bool {
    guard isEnabled,
      let slot = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now),
      now >= slot, now.timeIntervalSince(slot) < Self.tolerance,
      frequency.includes(weekday: calendar.component(.weekday, from: slot))
    else { return false }
    return lastRun.map { $0 < slot } ?? true
  }
}
