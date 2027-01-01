import Dependencies
import DependenciesMacros
import Foundation

/// Writes the summary the widget reads. Nothing is written when the App Group isn't available.
@DependencyClient
public struct WidgetSummaryClient: Sendable {
  public var write: @Sendable (_ summary: WidgetSummary) throws -> Void
}

extension WidgetSummaryClient: DependencyKey {
  public static var liveValue: Self {
    Self(write: { summary in
      guard let url = WidgetSummaryFile.url() else { return }
      try WidgetSummaryFile.write(summary, to: url)
    })
  }

  public static let previewValue = Self(write: { _ in })

  public static let testValue = Self(write: { _ in })
}

extension DependencyValues {
  public var widgetSummary: WidgetSummaryClient {
    get { self[WidgetSummaryClient.self] }
    set { self[WidgetSummaryClient.self] = newValue }
  }
}
