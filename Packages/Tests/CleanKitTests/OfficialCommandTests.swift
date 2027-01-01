@testable import CleanKit
import Foundation
import Testing

struct OfficialCommandTests {
  @Test func looksForTheCommandOnlyInTheFoldersGiven() throws {
    let command = try #require(OfficialCommand.forRule("npm.cache"))
    let folder = FileManager.default.temporaryDirectory.appending(path: "vassoura-bin-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.path(percentEncoded: false)
    #expect(CommandRunner.executable(for: command, in: [path]) == nil)

    let npm = folder.appending(path: "npm")
    try Data("#!/bin/sh\n".utf8).write(to: npm)
    // A file that can't be run is not the command.
    #expect(CommandRunner.executable(for: command, in: [path]) == nil)

    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: npm.path(percentEncoded: false))
    #expect(CommandRunner.executable(for: command, in: [path])?.hasSuffix("/npm") == true)
  }

  @Test func seesAnInstalledToolEvenIfItCannotBeRun() throws {
    let command = try #require(OfficialCommand.forRule("homebrew.cache"))
    let folder = FileManager.default.temporaryDirectory.appending(path: "vassoura-bin-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.path(percentEncoded: false)
    #expect(!CommandRunner.isInstalled(command, in: [path]))

    try Data().write(to: folder.appending(path: "brew"))
    #expect(CommandRunner.isInstalled(command, in: [path]))
    #expect(CommandRunner.executable(for: command, in: [path]) == nil)
  }

  @Test func aLanguageCacheHasItsToolsOwnCleanCommand() {
    #expect(OfficialCommand.forRule("go.modcache")?.line == "go clean -modcache")
    #expect(OfficialCommand.forRule("go.build")?.line == "go clean -cache")
    #expect(OfficialCommand.forRule("pip.cache")?.line == "pip cache purge")
    #expect(OfficialCommand.forRule("uv.cache")?.line == "uv cache clean")
    // Bundler, RubyGems, Cargo and Maven have no command that empties their caches.
    for ruleID in ["bundler.cache", "rubygems.specs", "cargo.registry", "maven.repository", "vscode.cache"] {
      #expect(OfficialCommand.forRule(ruleID) == nil, "\(ruleID)")
    }
  }

  /// Hugging Face's own prune is the only command for models; Ollama and LM Studio have none for the whole folder.
  @Test func aModelToolHasOnlyItsOwnCommandIfAnyOne() {
    #expect(OfficialCommand.forRule("huggingface.hub")?.line == "hf cache prune")
    #expect(OfficialCommand.forRule("ollama.models") == nil)
    #expect(OfficialCommand.forRule("lmstudio.models") == nil)
  }

  @Test func asksThePersonToTypeADockerPruneThatStillConfirms() {
    #expect(OfficialCommand.forRule("docker.data")?.lineToType == "docker system prune")
    #expect(OfficialCommand.forRule("npm.cache")?.lineToType == "npm cache clean --force")
  }
}
