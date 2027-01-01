@testable import AppFeature
import Foundation
import RulesKit
import Testing

struct SweepGroupTests {
  private func item(_ ruleID: String) -> SweepFeature.Item {
    SweepFeature.Item(
      path: ["Models"],
      url: URL(filePath: "/tmp/fake-home/Models", directoryHint: .isDirectory),
      sizeInBytes: 10,
      verdict: FolderVerdict(
        status: .review, owner: "Ollama", explanation: "A test folder.", ruleID: ruleID, isUserData: false
      )
    )
  }

  /// Local AI models are large, so they get their own group instead of being mixed into Toolchains.
  @Test func aModelHasItsOwnGroup() {
    let models = SweepFeature.groupName(item("ollama.models"))

    #expect(models == SweepFeature.GroupName(
      title: String(localized: .suggestionsGroupAiModels),
      subtitle: String(localized: .suggestionsGroupDownloadedModels)
    ))
    #expect(SweepFeature.groupName(item("huggingface.hub")) == models)
    #expect(SweepFeature.groupName(item("lmstudio.models")) == models)
    #expect(SweepFeature.groupName(item("swift.toolchain")) != models)
  }
}
