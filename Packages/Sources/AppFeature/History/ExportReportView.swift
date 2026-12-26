import ComposableArchitecture
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// What goes into the report, a preview of it, and where to save it.
struct ExportReportView: View {
  let store: StoreOf<HistoryFeature>

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
      Heading(
        String(localized: "Export report"),
        subtitle: String(localized: """
          Paths are written with ~, so your user name stays out. AI keys are never included.
          """)
      )
      Text("Include").font(.headline)
      toggle("Cleanups, with every item", \.cleanups) { .cleanupsIncluded($0) }
      toggle("Scans", \.scans) { .scansIncluded($0) }
      toggle("Comparison of the last two scans", \.comparison) { .comparisonIncluded($0) }
        .disabled(!store.state.canCompare)
      Text("Preview").font(.headline)
      ScrollView {
        Text(store.export?.text ?? "")
          .font(.system(.caption, design: .monospaced))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(Spacing.medium)
      }
      .frame(height: 180)
      .background(.quaternary.opacity(0.4))
      HStack {
        Text("Saved as a Markdown file.").detailStyle()
        Spacer()
        Button("Cancel", role: .cancel) { store.send(.exportCancelled) }
        Button("Export…") { store.send(.exportConfirmed) }
          .buttonStyle(.borderedProminent)
          .disabled(store.export?.options.isEmpty != false)
      }
    }
    .padding(Spacing.large)
    .frame(width: 560)
    .fileExporter(
      isPresented: Binding(
        get: { store.export?.isSaving == true },
        set: { if !$0 { store.send(.savingDismissed) } }
      ),
      document: MarkdownDocument(text: store.export?.text ?? ""),
      contentType: MarkdownDocument.type,
      defaultFilename: String(localized: "Vassoura report.md")
    ) { result in
      if case .success = result { store.send(.exportSaved) }
    }
  }

  private func toggle(
    _ title: LocalizedStringKey, _ option: KeyPath<HistoryReport.Options, Bool>,
    action: @escaping (Bool) -> HistoryFeature.Action
  ) -> some View {
    Toggle(
      title,
      isOn: Binding(
        get: { store.export?.options[keyPath: option] ?? false },
        set: { store.send(action($0)) }
      )
    )
  }
}

private struct MarkdownDocument: FileDocument {
  static let type = UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
  static let readableContentTypes = [type]

  var text: String

  init(text: String) {
    self.text = text
  }

  init(configuration: ReadConfiguration) throws {
    text = String(bytes: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: Data(text.utf8))
  }
}
