import SwiftUI
import WidgetKit

/// What the app writes for the widget: numbers and dates only.
struct WidgetSummary: Codable, Equatable {
    var freeBytes: Int64
    var sweepableBytes: Int64?
    var scanDate: Date?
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let summary = entry.summary {
                Text(ByteCountFormatter.string(fromByteCount: summary.freeBytes, countStyle: .file))
                    .font(.title2.bold())
                if let swept = summary.sweepableBytes {
                    Text(String(
                        format: String(localized: "widget.sweepable"),
                        ByteCountFormatter.string(fromByteCount: swept, countStyle: .file)
                    ))
                        .font(.caption)
                }
                if let date = summary.scanDate {
                    Text(date, style: .date)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("widget.noScan")
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FreeSpaceWidget: Widget {
    let kind = "io.github.gutoglup.Vassoura.Widget.free-space"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FreeSpaceProvider()) { entry in
            FreeSpaceWidgetView(entry: entry)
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
