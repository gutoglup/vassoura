import Dependencies
import DependenciesMacros
import Foundation
import SecretsKit

/// The file count and most common extensions of a folder. Names only.
public struct FolderContents: Equatable, Sendable {
  public var fileCount: Int
  public var commonExtensions: [String]

  public init(fileCount: Int, commonExtensions: [String]) {
    self.fileCount = fileCount
    self.commonExtensions = commonExtensions
  }
}

/// What the app asks of AI: the person's choice, one question at a time and the
/// log of what was sent.
@DependencyClient
public struct AIClient: Sendable {
  public var settings: @Sendable () -> AISettings = { AISettings() }
  public var saveSettings: @Sendable (_ settings: AISettings) -> Void
  public var isAppleAvailable: @Sendable () -> Bool = { false }
  public var hasKey: @Sendable (_ provider: AISettings.Provider) -> Bool = { _ in false }
  public var saveKey: @Sendable (_ key: APIKey, _ provider: AISettings.Provider) throws -> Void
  public var removeKey: @Sendable (_ provider: AISettings.Provider) throws -> Void
  public var test: @Sendable (_ settings: AISettings) async throws -> Void
  public var contents: @Sendable (_ folder: URL) async -> FolderContents = { _ in
    FolderContents(fileCount: 0, commonExtensions: [])
  }
  /// The names of the models an OpenAI-compatible server offers. The model
  /// chosen so far doesn't matter.
  public var models: @Sendable (_ settings: AISettings) async throws -> [String] = { _ in [] }
  /// The whole message that `ask` would send.
  public var message: @Sendable (_ card: FolderCard, _ settings: AISettings) throws -> String
  /// An earlier answer to the same question, so it isn't sent twice.
  public var answered: @Sendable (_ card: FolderCard, _ settings: AISettings) async -> SentRecord?
  /// The latest answer this provider and model gave about a folder, named as on
  /// the card. It needs nothing read from disk, so it can be shown at once.
  public var lastAnswer: @Sendable (_ folder: String, _ settings: AISettings) async -> SentRecord? = { _, _ in nil }
  /// Logs the request, sends it and logs what came back.
  public var ask: @Sendable (_ card: FolderCard, _ settings: AISettings) async throws -> SentRecord
  /// Newest first.
  public var records: @Sendable () async -> [SentRecord] = { [] }
}

extension AIClient: DependencyKey {
  public static var liveValue: Self {
    live(log: SentLog(), defaults: { .standard }, provider: liveProvider)
  }

  public static let testValue = Self()

  static func live(
    log: SentLog,
    defaults: @escaping @Sendable () -> UserDefaults,
    provider: @escaping @Sendable (AISettings) throws -> any AIProvider
  ) -> Self {
    var client = keys()
    client.settings = {
      defaults().data(forKey: "aiSettings").flatMap { try? JSONDecoder().decode(AISettings.self, from: $0) }
        ?? AISettings()
    }
    client.saveSettings = { defaults().set(try? JSONEncoder().encode($0), forKey: "aiSettings") }
    client.isAppleAvailable = { AppleProvider.availability == .available }
    client.contents = { FolderContents(of: $0) }
    client.message = { try message($0, $1) }
    client.answered = { card, settings in
      let asked = question(card, settings)
      return await log.records().last { $0.question == asked && $0.answer != nil }
    }
    client.lastAnswer = { folder, settings in
      let asked = asker(settings) + "\n"
      return await log.records().last {
        $0.folder == folder && $0.question.hasPrefix(asked) && $0.answer != nil
      }
    }
    client.ask = { card, settings in
      @Dependency(\.date) var date
      @Dependency(\.uuid) var uuid
      let chosen = try provider(settings)
      var record = SentRecord(
        id: uuid(), date: date.now, folder: card.path, provider: settings.provider,
        destination: settings.destination, message: try message(card, settings), question: question(card, settings)
      )
      // Kept before sending: what can't be logged is not sent.
      try await log.keep(record)
      do {
        record.answer = try await chosen.classify(card)
      } catch {
        record.failure = words(for: error)
      }
      try await log.keep(record)
      return record
    }
    client.records = { await log.records().reversed() }
    return client
  }

  /// What needs the Keychain.
  private static func keys() -> Self {
    @Dependency(\.secrets) var secrets
    var client = Self()
    client.hasKey = { provider in
      provider.keyed.map { (try? secrets.read($0)) != nil } ?? false
    }
    client.saveKey = { key, provider in
      if let keyed = provider.keyed { try secrets.save(key, keyed) }
    }
    client.removeKey = { provider in
      if let keyed = provider.keyed { try secrets.remove(keyed) }
    }
    client.test = { settings in
      if settings.provider == .anthropic {
        try await anthropic(settings).test()
        return
      }
      guard let server = settings.server else { throw ClassifierError.providerUnavailable }
      let key = settings.isKeyForThisAddress ? try secrets.read(.openAICompatible) : nil
      try await OpenAICompatibleProvider(server: server, key: key).test()
    }
    client.models = { settings in
      // Listing needs an address, not a model yet.
      guard let server = OpenAIServer(address: settings.address, model: "any") else { return [] }
      let key = settings.isKeyForThisAddress ? try secrets.read(.openAICompatible) : nil
      return try await OpenAICompatibleProvider(server: server, key: key).models()
    }
    return client
  }

  private static func anthropic(_ settings: AISettings) throws -> AnthropicProvider {
    guard let provider = try AnthropicProvider.withSavedKey(model: settings.claudeModel) else {
      throw ClassifierError.missingKey
    }
    return provider
  }

  /// Tells whether a later question would be the same one.
  private static func question(_ card: FolderCard, _ settings: AISettings) -> String {
    "\(asker(settings))\n\(card.signature)"
  }

  /// Who is asked: another provider or model gives answers of its own.
  static func asker(_ settings: AISettings, language: String = AnswerLanguage.current) -> String {
    // An answer in another language is another answer. English adds nothing, so
    // what was saved before the app asked for a language is still found.
    let suffix = language.hasPrefix("en") ? "" : "|\(language)"
    let model = switch settings.provider {
    case .off: ""
    case .apple: AppleProvider.name
    case .openAICompatible: settings.server?.cacheName ?? ""
    case .anthropic: "anthropic/\(settings.claudeModel)"
    }
    return model + suffix
  }

  private static func message(_ card: FolderCard, _ settings: AISettings) throws -> String {
    switch settings.provider {
    case .off: throw ClassifierError.noProvider
    case .apple: AppleProvider.instructions() + "\n\n" + (try AppleProvider.prompt(for: card))
    case .openAICompatible, .anthropic:
      ModelPrompt.instructions() + "\n\n" + (try ModelPrompt.message(for: card))
    }
  }

  @Sendable
  private static func liveProvider(_ settings: AISettings) throws -> any AIProvider {
    @Dependency(\.secrets) var secrets
    switch settings.provider {
    case .off: throw ClassifierError.noProvider
    case .apple: return AppleProvider()
    case .anthropic: return try anthropic(settings)
    case .openAICompatible:
      guard let server = settings.server else { throw ClassifierError.providerUnavailable }
      let key = settings.isKeyForThisAddress ? try secrets.read(.openAICompatible) : nil
      return OpenAICompatibleProvider(server: server, key: key)
    }
  }

  private static func words(for error: ClassifierError) -> String {
    switch error {
    case .noProvider: String(localized: "No provider is chosen.")
    case .providerUnavailable: String(localized: """
      The provider isn't ready. Check the address, the model and the settings.
      """)
    case .noAnswer: String(localized: "The provider gave no answer for this folder.")
    case .requestLimitReached: String(localized: "This scan already made all the requests you allow.")
    case .insecureAddress: String(localized: "A key is only sent to another computer over https.")
    case .noRecordedAnswer: String(localized: "There is no answer for this folder.")
    case .missingKey: String(localized: "Save an API key first.")
    }
  }

  /// An error for the person. It never repeats what a server said.
  public static func words(for error: any Error) -> String {
    switch error {
    case let error as ClassifierError: words(for: error)
    case let error as KeyTestFailure: error.localizedDescription
    case let error as SecretsError: error.localizedDescription
    default: String(localized: "The request could not be completed.")
    }
  }
}

extension FolderContents {
  /// Stops counting here, so a huge folder doesn't take minutes.
  static let limit = 100_000

  private static func isMediaLibrary(_ url: URL) -> Bool {
    let name = url.lastPathComponent
    let parent = url.deletingLastPathComponent().lastPathComponent
    return ["photoslibrary", "photolibrary", "migratedphotolibrary", "musiclibrary", "tvlibrary"]
      .contains(url.pathExtension.lowercased())
      || (parent == "Music" && (name == "Music" || name == "iTunes")) || (parent == "Movies" && name == "TV")
  }

  init(of folder: URL) {
    var count = 0
    var extensions: [String: Int] = [:]
    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
    while count < Self.limit, let file = files?.nextObject() as? URL {
      // Opening a media library would ask the person for access to it.
      if Self.isMediaLibrary(file) {
        files?.skipDescendants()
        continue
      }
      guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
      count += 1
      let pathExtension = file.pathExtension.lowercased()
      // A long "extension" is usually part of a name.
      if !pathExtension.isEmpty, pathExtension.count <= 12 { extensions[pathExtension, default: 0] += 1 }
    }
    let common = extensions.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
    self.init(fileCount: count, commonExtensions: common.prefix(FolderCard.listLimit).map(\.key))
  }
}

extension DependencyValues {
  public var aiClient: AIClient {
    get { self[AIClient.self] }
    set { self[AIClient.self] = newValue }
  }
}
