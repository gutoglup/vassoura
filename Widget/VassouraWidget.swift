import SwiftUI
import WidgetKit

/// What the app writes for the widget: numbers and dates only.
struct WidgetSummary: Codable, Equatable {
    var freeBytes: Int64
    var sweepableBytes: Int64?
    var scanDate: Date?
    /// Optional so that a summary written before the limit existed still reads.
    var limitGB: Int?

    /// Free space is shown in color only below the limit the person chose, never as an alarm.
    var isBelowLimit: Bool {
        guard let limitGB, limitGB > 0 else { return false }
        return freeBytes < Int64(limitGB) * 1_000_000_000
    }
}

struct FreeSpaceEntry: TimelineEntry {
    let date: Date
    let summary: WidgetSummary?
}

enum WidgetSummaryFile {
    static let appGroup = "group.io.github.gutoglup.Vassoura"
    static let fileName = "widget-summary.json"

    static func read() -> WidgetSummary? {
        guard let url = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: fileName),
            let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSummary.self, from: data)
    }
}

struct FreeSpaceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FreeSpaceEntry {
        FreeSpaceEntry(date: .now, summary: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (FreeSpaceEntry) -> Void) {
        completion(FreeSpaceEntry(date: .now, summary: WidgetSummaryFile.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FreeSpaceEntry>) -> Void) {
        let entry = FreeSpaceEntry(date: .now, summary: WidgetSummaryFile.read())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600))))
    }
}

struct FreeSpaceWidgetView: View {
    let entry: FreeSpaceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let summary = entry.summary {
            measured(summary)
        } else {
            Text("widget.noScan")
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func measured(_ summary: WidgetSummary) -> some View {
        let free = ByteCountFormatter.string(fromByteCount: summary.freeBytes, countStyle: .file)
        return VStack(alignment: .leading, spacing: 4) {
            Text(String(format: String(localized: "widget.free"), free))
                .font(.title2.bold())
                .foregroundStyle(summary.isBelowLimit ? Color.orange : Color.primary)
            if let swept = summary.sweepableBytes {
                Text(String(
                    format: String(localized: "widget.sweepable"),
                    ByteCountFormatter.string(fromByteCount: swept, countStyle: .file)
                ))
                .font(.caption)
            }
            if let date = summary.scanDate {
                Text(String(format: String(localized: "widget.measured"), date.formatted(date: .abbreviated, time: .omitted)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FreeSpaceWidget: Widget {
    let kind = "io.github.gutoglup.Vassoura.Widget.free-space"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FreeSpaceProvider()) { entry in
            // Opens Sweep in the app. Must match WidgetLink in AppFeature.
            FreeSpaceWidgetView(entry: entry)
                .widgetURL(URL(string: "vassoura://sweep"))
        }
        .configurationDisplayName("widget.name")
        .description("widget.description")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct VassouraWidgetBundle: WidgetBundle {
    var body: some Widget {
        FreeSpaceWidget()
    }
}
