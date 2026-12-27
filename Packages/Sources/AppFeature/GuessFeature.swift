import ClassifierKit
import CleanKit
import ComposableArchitecture
import Foundation
import ScanKit

/// The AI guess about the selected folder. It only informs: nothing here
/// selects, sweeps or changes the status of a folder.
@Reducer
public struct GuessFeature {
  /// The selected folder, when no rule recognizes it.
  public struct Target: Equatable, Sendable {
    public var path: [String]
    public var url: URL
    public var sizeInBytes: Int64
    public var lastUsed: Date?

    public init(path: [String], url: URL, sizeInBytes: Int64, lastUsed: Date?) {
      self.path = path
      self.url = url
      self.sizeInBytes = sizeInBytes
      self.lastUsed = lastUsed
    }
  }

  public enum Status: Equatable, Sendable {
    /// No provider, or a folder that is never described.
    case hidden
    /// The person said not to send; they can still ask.
    case available
    case asking
    case answered(SentRecord)
    case failed(String)
    case limitReached

    var isAnswered: Bool {
      if case .answered = self { true } else { false }
    }
  }

  /// A first request to another computer, waiting for the person.
  public struct Confirmation: Equatable, Identifiable, Sendable {
    public var card: FolderCard
    public var settings: AISettings
    public var message: String
    public var id: String { card.path }
  }

  @ObservableState
  public struct State: Equatable {
    public var target: Target?
    public var status: Status = .hidden
    public var confirmation: Confirmation?
    /// Requests made since the last scan.
    public var requests = 0
    var scanDate: Date?
    var declined = false
    var asking: Set<[String]> = []

    public init() {}
  }

  public enum Action: Equatable {
    case scanChanged(Date)
    case selected(Target?)
    case prepared(FolderCard, AISettings)
    case answerFound(SentRecord)
    case askTapped
    case sendTapped
    case dontSendTapped
    case finished([String], Status)
  }

  private enum CancelID { case prepare }

  @Dependency(\.aiClient) var aiClient
  @Dependency(\.explainableFolders) var explainableFolders
  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.homeFolder) var homeFolder
  @Dependency(\.continuousClock) var clock

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case let .scanChanged(date):
        // The view reports the same scan again each time it appears.
        guard state.scanDate != date else { return .none }
        state.scanDate = date
        state.requests = 0
        return .none

      case let .selected(target):
        state.target = target
        state.confirmation = nil
        state.status = .hidden
        guard let target else { return .cancel(id: CancelID.prepare) }
        if state.asking.contains(target.path) {
          state.status = .asking
          return .cancel(id: CancelID.prepare)
        }
        return prepare(target, after: .milliseconds(600))

      case .askTapped:
        state.declined = false
        return state.target.map { prepare($0, after: .zero) } ?? .none

      case let .prepared(card, settings):
        if state.requests >= settings.requestsPerScan {
          if !state.status.isAnswered { state.status = .limitReached }
          return .none
        }
        guard settings.needsApproval else { return ask(&state, card, settings) }
        // An answer already on screen stays there while the person decides.
        if !state.status.isAnswered { state.status = .available }
        if !state.declined, let message = try? aiClient.message(card, settings) {
          state.confirmation = Confirmation(card: card, settings: settings, message: message)
        }
        return .none

      case let .answerFound(record):
        state.status = .answered(record)
        return .none

      case .sendTapped:
        guard let confirmation = state.confirmation else { return .none }
        state.confirmation = nil
        // What was shown is for the settings of that moment.
        guard aiClient.settings() == confirmation.settings else { return .none }
        var settings = confirmation.settings
        settings.approvedAddress = settings.approvalAddress
        aiClient.saveSettings(settings)
        return ask(&state, confirmation.card, settings)

      case .dontSendTapped:
        state.confirmation = nil
        state.declined = true
        return .none

      case let .finished(path, status):
        state.asking.remove(path)
        if state.target?.path == path { state.status = status }
        return .none
      }
    }
  }

  /// Shows a saved answer at once. Then builds the card, after a pause so that
  /// arrowing down the list asks nothing, in case the folder has changed since.
  private func prepare(_ target: Target, after pause: Duration) -> Effect<Action> {
    .run { [aiClient, explainableFolders, scanIndex, clock, homeFolder] send in
      let current = aiClient.settings()
      if current.provider != .off, explainableFolders.allows(target.url) {
        let path = FolderCard(folder: target.url, home: homeFolder(), fileCount: 0, sizeInBytes: 0).path
        if let saved = await aiClient.lastAnswer(path, current) { await send(.answerFound(saved)) }
      }
      try await clock.sleep(for: pause)
      let settings = aiClient.settings()
      guard settings.provider != .off, explainableFolders.allows(target.url) else { return }
      let subfolders = try await scanIndex.children(target.path)
      let contents = await aiClient.contents(target.url)
      let card = FolderCard(
        folder: target.url, home: homeFolder(), largestSubfolders: subfolders.map(\.name),
        commonExtensions: contents.commonExtensions, fileCount: contents.fileCount,
        sizeInBytes: target.sizeInBytes, lastModified: target.lastUsed
      )
      if let record = await aiClient.answered(card, settings) {
        await send(.answerFound(record))
      } else {
        await send(.prepared(card, settings))
      }
    }
    .cancellable(id: CancelID.prepare, cancelInFlight: true)
  }

  /// Not cancellable: what was sent can't be taken back, so it is finished and logged.
  private func ask(_ state: inout State, _ card: FolderCard, _ settings: AISettings) -> Effect<Action> {
    guard let path = state.target?.path else { return .none }
    state.requests += 1
    state.asking.insert(path)
    state.status = .asking
    return .run { [aiClient] send in
      let record = try await aiClient.ask(card, settings)
      await send(.finished(path, record.answer == nil ? .failed(record.failure ?? "") : .answered(record)))
    } catch: { error, send in
      await send(.finished(path, .failed(AIClient.words(for: error))))
    }
  }
}
