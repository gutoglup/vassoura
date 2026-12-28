import ClassifierKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// Every request made to a provider, newest first.
@Reducer
public struct SentLogFeature {
  @ObservableState
  public struct State: Equatable {
    public var records: [SentRecord] = []
    public var selection: SentRecord.ID?

    public init() {}

    public var selected: SentRecord? { records.first { $0.id == selection } }
  }

  public enum Action: Equatable {
    case reload
    case loaded([SentRecord])
    case selected(SentRecord.ID?)
  }

  @Dependency(\.aiClient) var aiClient

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .reload:
        return .run { [aiClient] send in await send(.loaded(aiClient.records())) }
      case let .loaded(records):
        state.records = records
        if state.selected == nil { state.selection = records.first?.id }
        return .none
      case let .selected(id):
        state.selection = id
        return .none
      }
    }
  }
}

/// The "What Was Sent" window.
public struct SentLogRootView: View {
  public static let windowID = "what-was-sent"

  @State private var store = Store(initialState: SentLogFeature.State()) {
    SentLogFeature()
  }

  public init() {}

  public var body: some View {
    SentLogView(store: store)
  }
}

struct SentLogView: View {
  let store: StoreOf<SentLogFeature>
  @Environment(\.controlActiveState) private var controlActiveState

  var body: some View {
    Group {
      if store.records.isEmpty {
        ContentUnavailableView(
          .sentLogEmptyTitle,
          systemImage: "paperplane",
          description: Text(.sentLogEmptyMessage)
        )
      } else {
        HSplitView {
          list.frame(minWidth: 200, idealWidth: 240, maxWidth: 320)
          detail.frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
    .frame(minWidth: 640, minHeight: 440)
    .onChange(of: controlActiveState, initial: true) { store.send(.reload) }
  }

  private var list: some View {
    List(selection: Binding(get: { store.selection }, set: { store.send(.selected($0)) })) {
      ForEach(store.records) { record in
        VStack(alignment: .leading) {
          Text(URL(filePath: record.folder).lastPathComponent)
            .font(Typography.rowTitle)
          let sent = record.date.formatted(date: .abbreviated, time: .shortened)
          Text(.sentLogRowDestinationValue(first: record.destination, second: sent))
            .detailStyle()
        }
        .tag(record.id)
      }
    }
  }

  @ViewBuilder
  private var detail: some View {
    if let record = store.selected {
      VStack(alignment: .leading, spacing: Spacing.medium) {
        LabeledContent(
          .sentLogDetailDestinationLabel,
          value: String(
            localized: .sentLogRowDestinationValue(first: record.provider.title, second: record.destination)
          )
        )
        LabeledContent(.sentLogDetailDateLabel, value: record.date.formatted(date: .long, time: .shortened))
        Text(.sentLogDetailRequestTitle)
          .font(Typography.rowTitle)
        MessageBox(record.message)
        Text(.sentLogDetailAnswerTitle)
          .font(Typography.rowTitle)
        MessageBox(reply(record))
          .frame(height: 110)
      }
      .padding(Spacing.large)
    }
  }

  private func reply(_ record: SentRecord) -> String {
    guard let answer = record.answer else { return record.failure ?? String(localized: .sentLogDetailAnswerNone) }
    return """
      owner: \(answer.owner ?? "unknown")
      confidence: \(answer.confidenceWord)
      \(answer.explanation)
      """
  }
}
