import Foundation

/// Where the app writes the widget's summary: numbers and dates only, never folder names.
/// The widget extension reads the same file through the same App Group.
enum WidgetSummaryLocation {
    static let appGroup = "group.io.github.gutoglup.Vassoura"
    static let fileName = "widget-summary.json"

    static func url() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: fileName)
    }
}
