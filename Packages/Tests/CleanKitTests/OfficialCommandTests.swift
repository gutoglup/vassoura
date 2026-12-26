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
}
