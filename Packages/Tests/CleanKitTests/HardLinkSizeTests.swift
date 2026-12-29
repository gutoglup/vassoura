@testable import CleanKit
import Foundation
@testable import RulesKit
@testable import ScanKit
import Testing

private let derivedData = "Library/Developer/Xcode/DerivedData"

private extension Sandbox {
  /// Gives the file at `path` another name.
  func link(_ path: String, as other: String) throws {
    let url = home.appending(path: other)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.linkItem(at: home.appending(path: path), to: url)
  }

  func scannedBytes(_ path: String) async throws -> Int64 {
    try await Scanner(request: ScanRequest(root: folder(path)), report: { _ in }).run().totalBytes
  }

  func delete(_ path: String) async -> CleanOutcome {
    await cleaner().clean(CleanItem(folder: folder(path), method: .deletePermanently, offeredAs: .canSweep))
  }
}

struct HardLinkSizeTests {
  @Test(arguments: [CleanMethod.trash, .deletePermanently])
  func countsAFileWithSeveralNamesInsideOnce(method: CleanMethod) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/a/file")
    try sandbox.link("\(derivedData)/a/file", as: "\(derivedData)/a/again")
    try sandbox.link("\(derivedData)/a/file", as: "\(derivedData)/b/again")
    try sandbox.file("\(derivedData)/b/alone")
    let scanned = try await sandbox.scannedBytes(derivedData)

    let outcome = await sandbox.cleaner()
      .clean(CleanItem(folder: sandbox.folder(derivedData), method: method, offeredAs: .canSweep))

    #expect(outcome.refusal == nil)
    #expect(outcome.freedBytes + outcome.trashedBytes == scanned)
  }

  @Test func leavesOutAFileThatKeepsANameOutside() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("elsewhere/kept")
    try sandbox.link("elsewhere/kept", as: "\(derivedData)/one")
    try sandbox.link("elsewhere/kept", as: "\(derivedData)/two")
    try sandbox.file("\(derivedData)/alone")
    let alone = try await sandbox.scannedBytes(derivedData) / 2

    let outcome = await sandbox.delete(derivedData)

    #expect(outcome.freedBytes == alone)
    #expect(sandbox.exists("elsewhere/kept"))
  }

  @Test func countsASharedFileWhenItsLastFolderGoes() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/first/file")
    try sandbox.link("\(derivedData)/first/file", as: "\(derivedData)/second/file")
    let size = try await sandbox.scannedBytes(derivedData)

    let first = await sandbox.delete("\(derivedData)/first")
    let second = await sandbox.delete("\(derivedData)/second")

    #expect(first.freedBytes == 0)
    #expect(second.freedBytes == size)
  }

  @Test func countsOnceInAFolderPickedByHand() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/file")
    try sandbox.link("stuff/file", as: "stuff/deeper/again")
    let size = try await sandbox.scannedBytes("stuff")
    try sandbox.file("elsewhere/kept")
    try sandbox.link("elsewhere/kept", as: "stuff/shared")
    let cleaner = sandbox.cleaner()

    let review = try await cleaner.review(sandbox.folder("stuff"), scanRoot: sandbox.home, offeredAs: .review)
    let outcome = await cleaner.trash(review)

    #expect(review.sizeInBytes == size)
    #expect(outcome.trashedBytes == size)
    #expect(sandbox.exists("elsewhere/kept"))
  }
}
