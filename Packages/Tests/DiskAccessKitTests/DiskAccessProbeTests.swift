import DiskAccessKit
import Foundation
import Testing

@Suite("DiskAccessProbe")
struct DiskAccessProbeTests {
  @Test func unknownWhenNoCandidateExists() throws {
    let root = try TemporaryDirectory()
    let probe = DiskAccessProbe(candidates: [root.url.appending(path: "missing.db")])

    #expect(probe.check() == .unknown)
  }

  @Test func grantedWhenFirstExistingFileIsReadable() throws {
    let root = try TemporaryDirectory()
    let file = try root.makeFile("TCC.db")
    let probe = DiskAccessProbe(candidates: [root.url.appending(path: "missing.db"), file])

    #expect(probe.check() == .granted)
  }

  @Test func grantedWhenDirectoryIsListable() throws {
    let root = try TemporaryDirectory()
    let folder = try root.makeDirectory("Mail")
    let probe = DiskAccessProbe(candidates: [folder])

    #expect(probe.check() == .granted)
  }

  @Test func limitedWhenFileExistsButCannotBeOpened() throws {
    let root = try TemporaryDirectory()
    let file = try root.makeFile("TCC.db")
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path(percentEncoded: false))
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path(percentEncoded: false))
    }
    let probe = DiskAccessProbe(candidates: [file])

    #expect(probe.check() == .limited)
  }

  @Test func liveProbeLooksInsideTheHomeLibrary() {
    let home = URL(filePath: "/Users/example", directoryHint: .isDirectory)
    let paths = DiskAccessProbe.live(homeDirectory: home).candidates.map { $0.path(percentEncoded: false) }

    #expect(paths.allSatisfy { $0.hasPrefix("/Users/example/Library/") })
    #expect(paths.contains("/Users/example/Library/Application Support/com.apple.TCC/TCC.db"))
  }
}

/// A folder under the system temporary directory, removed on deinit.
private final class TemporaryDirectory {
  let url: URL

  init() throws {
    url = FileManager.default.temporaryDirectory
      .appending(path: "VassouraTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: url)
  }

  func makeFile(_ name: String) throws -> URL {
    let file = url.appending(path: name)
    try Data("probe".utf8).write(to: file)
    return file
  }

  func makeDirectory(_ name: String) throws -> URL {
    let folder = url.appending(path: name, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }
}
