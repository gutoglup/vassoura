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
        String(localized: .historyExportTitle),
        subtitle: String(localized: .historyExportPrivacyDetail)
      )
      Text(.historyExportIncludeTitle).font(.headline)
      toggle(.historyExportIncludeCleanups, \.cleanups) { .cleanupsIncluded($0) }
      toggle(.historyExportIncludeScans, \.scans) { .scansIncluded($0) }
      toggle(.historyExportIncludeComparison, \.comparison) { .comparisonIncluded($0) }
        .disabled(!store.state.canCompare)
      Text(.historyExportPreviewTitle).font(.headline)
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
        Text(.historyExportFormatDetail).detailStyle()
        Spacer()
        Button(.historyExportCancelButton, role: .cancel) { store.send(.exportCancelled) }
        Button(.historyExportSaveButton) { store.send(.exportConfirmed) }
          .primaryButton()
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
      defaultFilename: String(localized: .historyExportFileName)
    ) { result in
      if case .success = result { store.send(.exportSaved) }
    }
  }

  private func toggle(
    _ title: LocalizedStringResource, _ option: KeyPath<HistoryReport.Options, Bool>,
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
