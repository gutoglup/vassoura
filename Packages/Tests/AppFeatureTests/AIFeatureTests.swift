import ClassifierKit
import CleanKit
import ComposableArchitecture
import Foundation
import ScanKit
import SecretsKit
import Testing

@testable import AppFeature

private let target = GuessFeature.Target(
  path: ["tool"], url: URL(filePath: "/Users/someone/tool"), sizeInBytes: 1, lastUsed: nil
)

private func settings(_ address: String = "https://api.example.com/v1") -> AISettings {
  var settings = AISettings()
  settings.provider = .openAICompatible
  settings.address = address
  settings.model = "a-model"
  return settings
}

private func record(_ path: String = "~/tool") -> SentRecord {
  SentRecord(
    id: UUID(0), date: Date(timeIntervalSince1970: 0), folder: path, provider: .openAICompatible,
    destination: "api.example.com", message: "message",
    answer: Classification(owner: nil, kind: .cache, isSafeToDelete: true, confidence: 1, explanation: "A cache.")
  )
}

@MainActor
private func store(
  _ saved: LockIsolated<AISettings>, asked: LockIsolated<Int> = LockIsolated(0), allows: Bool = true,
  earlier: SentRecord? = nil
) -> TestStoreOf<GuessFeature> {
  let store = TestStore(initialState: GuessFeature.State()) {
    GuessFeature()
  } withDependencies: {
    $0.continuousClock = ImmediateClock()
    $0.explainableFolders.allows = { _ in allows }
    $0.scanIndex.children = { _ in [] }
    $0.aiClient.settings = { saved.value }
    $0.aiClient.saveSettings = { saved.setValue($0) }
    $0.aiClient.contents = { _ in FolderContents(fileCount: 1, commonExtensions: []) }
    $0.aiClient.answered = { _, _ in nil }
    $0.aiClient.lastAnswer = { _, _ in earlier }
    $0.aiClient.message = { _, _ in "message" }
    $0.aiClient.ask = { _, _ in
      asked.withValue { $0 += 1 }
      return record()
    }
  }
  store.exhaustivity = .off
  return store
}

@MainActor
@Suite struct GuessFeatureTests {
  @Test func nothingGoesToAnotherComputerBeforeThePersonSaysSo() async {
    let saved = LockIsolated(settings())
    let asked = LockIsolated(0)
    let store = store(saved, asked: asked)
    await store.send(.selected(target))
    await store.receive(\.prepared)
    #expect(store.state.confirmation?.message == "message")
    #expect(asked.value == 0)

    await store.send(.sendTapped)
    await store.receive(\.finished)
    #expect(asked.value == 1)
    #expect(store.state.status == .answered(record()))
    #expect(saved.value.approvedAddress == "https://api.example.com/v1")
  }

  @Test func dontSendSendsNothingAndStopsAsking() async {
    let asked = LockIsolated(0)
    let store = store(LockIsolated(settings()), asked: asked)
    await store.send(.selected(target))
    await store.receive(\.prepared)
    await store.send(.dontSendTapped)
    await store.send(.selected(target))
    await store.receive(\.prepared)
    #expect(store.state.confirmation == nil)
    #expect(store.state.status == .available)
    #expect(asked.value == 0)
  }

  @Test func sendsNothingWhenTheSettingsChangedUnderTheSheet() async {
    let saved = LockIsolated(settings())
    let asked = LockIsolated(0)
    let store = store(saved, asked: asked)
    await store.send(.selected(target))
    await store.receive(\.prepared)
    saved.setValue(settings("https://other.example.com/v1"))
    await store.send(.sendTapped)
    #expect(asked.value == 0)
  }

  @Test func stopsAtTheLimitOfTheScan() async {
    var edited = settings("http://localhost:1234/v1")
    edited.requestsPerScan = 1
    let local = edited
    let asked = LockIsolated(0)
    let store = store(LockIsolated(local), asked: asked)
    await store.send(.scanChanged(Date(timeIntervalSince1970: 1)))
    await store.send(.selected(target))
    await store.receive(\.finished)
    await store.send(.selected(target))
    await store.receive(\.prepared)
    #expect(store.state.status == .limitReached)
    // The same scan shown again doesn't start the count over.
    await store.send(.scanChanged(Date(timeIntervalSince1970: 1)))
    #expect(store.state.requests == 1)
    await store.send(.scanChanged(Date(timeIntervalSince1970: 2)))
    #expect(store.state.requests == 0)
    #expect(asked.value == 1)
  }

  @Test func aSavedAnswerShowsAtOnceAndAnUnchangedFolderSendsNothing() async {
    let asked = LockIsolated(0)
    let clock = TestClock()
    let store = store(LockIsolated(settings()), asked: asked, earlier: record())
    store.dependencies.continuousClock = clock
    store.dependencies.aiClient.answered = { _, _ in record() }
    await store.send(.selected(target))
    // Before the pause is over.
    await store.receive(\.answerFound)
    #expect(store.state.status == .answered(record()))
    await clock.advance(by: .seconds(1))
    await store.receive(\.answerFound)
    #expect(store.state.confirmation == nil)
    #expect(asked.value == 0)
  }

  @Test func aChangedFolderKeepsTheSavedAnswerUntilThePersonDecides() async {
    let asked = LockIsolated(0)
    let store = store(LockIsolated(settings()), asked: asked, earlier: record())
    await store.send(.selected(target))
    await store.receive(\.answerFound)
    await store.receive(\.prepared)
    #expect(store.state.status == .answered(record()))
    #expect(store.state.confirmation != nil)
    #expect(asked.value == 0)
  }

  @Test(arguments: [true, false])
  func describesNothingWithoutAProviderOrInAPrivateFolder(hasProvider: Bool) async {
    let store = store(LockIsolated(hasProvider ? settings() : AISettings()), allows: !hasProvider)
    await store.send(.selected(target))
    await store.finish()
    #expect(store.state.status == .hidden)
  }
}

@MainActor
@Suite struct AISettingsFeatureTests {
  @Test func aNewProviderOrAddressAsksAgain() async {
    var approved = settings()
    approved.approvedAddress = "https://api.example.com/v1"
    var initial = AISettingsFeature.State()
    initial.settings = approved
    let store = TestStore(initialState: initial) {
      AISettingsFeature()
    } withDependencies: {
      $0.aiClient.saveSettings = { _ in }
      $0.aiClient.hasKey = { _ in false }
    }
    await store.send(.addressChanged("https://other.example.com/v1")) {
      $0.settings.address = "https://other.example.com/v1"
      $0.settings.approvedAddress = nil
    }
    await store.send(.providerSelected(.off)) {
      $0.settings.provider = .off
    }
  }

  @Test func anAnthropicKeyIsKeptApartFromTheServerKey() async {
    let saved = LockIsolated<[AISettings.Provider]>([])
    var initial = AISettingsFeature.State()
    initial.settings = settings()
    initial.keyText = "typed-for-the-server"
    let store = TestStore(initialState: initial) {
      AISettingsFeature()
    } withDependencies: {
      $0.aiClient.hasKey = { _ in false }
      $0.aiClient.saveKey = { _, provider in saved.withValue { $0.append(provider) } }
      $0.aiClient.saveSettings = { _ in }
      $0.aiClient.test = { _ in }
    }
    await store.send(.providerSelected(.anthropic)) {
      $0.keyText = ""
      $0.settings.provider = .anthropic
    }
    await store.send(.keyTextChanged("sk-ant-test-not-a-real-key")) {
      $0.keyText = "sk-ant-test-not-a-real-key"
    }
    await store.send(.testTapped) {
      $0.keyText = ""
      $0.hasKey = true
      $0.test = .testing
    }
    await store.receive(\.tested) { $0.test = .works }
    #expect(saved.value == [.anthropic])
  }

  @Test func testSavesTheKeyForTheAddressAndForgetsTheText() async {
    let keys = LockIsolated<[APIKey]>([])
    var initial = AISettingsFeature.State()
    initial.settings = settings()
    initial.keyText = "sk-test-not-a-real-key"
    let store = TestStore(initialState: initial) {
      AISettingsFeature()
    } withDependencies: {
      $0.aiClient.saveKey = { key, _ in keys.withValue { $0.append(key) } }
      $0.aiClient.saveSettings = { _ in }
      $0.aiClient.test = { _ in }
      $0.aiClient.models = { _ in ["a-model"] }
    }
    await store.send(.testTapped) {
      $0.keyText = ""
      $0.hasKey = true
      $0.settings.keyAddress = "https://api.example.com/v1"
      $0.test = .testing
    }
    await store.receive(\.tested) { $0.test = .works }
    await store.receive(\.modelsLoaded) { $0.models = ["a-model"] }
    #expect(keys.value == [APIKey("sk-test-not-a-real-key")])
  }

  @Test func choosingAServiceFillsItsAddressAndAsksAgain() async {
    var initial = AISettingsFeature.State()
    initial.settings = settings()
    initial.settings.approvedAddress = "https://api.example.com/v1"
    let store = TestStore(initialState: initial) {
      AISettingsFeature()
    } withDependencies: {
      $0.aiClient.saveSettings = { _ in }
    }
    await store.send(.serviceSelected(.openRouter)) { $0.settings.model = "" }
    await store.receive(\.addressChanged) {
      $0.settings.address = "https://openrouter.ai/api/v1"
      $0.settings.approvedAddress = nil
    }
    #expect(store.state.service == .openRouter)
  }
}
