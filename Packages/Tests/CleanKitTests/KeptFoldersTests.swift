@testable import CleanKit
import Foundation
import Testing

private let cache = "Library/Developer/Xcode/DerivedData"

struct KeptFoldersTests {
  @Test func keepsAFolderAndStopsKeepingIt() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let store = KeptFolders(file: sandbox.root.appending(path: "kept.json"))

    #expect(try store.load().isEmpty)
    try store.keep(sandbox.folder(cache))
    try store.keep(sandbox.folder(cache))
    #expect(try store.load().count == 1)
    try store.stopKeeping(sandbox.folder(cache))
    #expect(try store.load().isEmpty)
  }

  @Test func aListThatCannotBeReadThrows() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let file = sandbox.root.appending(path: "kept.json")
    try Data("not a list".utf8).write(to: file)

    #expect(throws: (any Error).self) { try KeptFolders(file: file).load() }
  }

  @Test func neverCleansAKeptFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    var cleaner = sandbox.cleaner()
    cleaner.kept = { [sandbox.folder(cache)] }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(cache), offeredAs: .canSweep))

    #expect(outcome.refusal == .kept(folder: "DerivedData"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func neverCleansInsideAKeptFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    var cleaner = sandbox.cleaner()
    cleaner.kept = { [sandbox.folder(cache)] }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder("\(cache)/app"), offeredAs: .canSweep))

    #expect(outcome.refusal == .kept(folder: "DerivedData"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func neverCleansAFolderThatContainsAKeptOne() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    var cleaner = sandbox.cleaner()
    cleaner.kept = { [sandbox.folder("\(cache)/app")] }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(cache), offeredAs: .canSweep))

    #expect(outcome.refusal == .kept(folder: "app"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func letterCaseCannotGetAroundAKeptFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    var cleaner = sandbox.cleaner()
    let other = sandbox.home.path(percentEncoded: false) + "/library/developer/xcode/derivedData"
    cleaner.kept = { [URL(filePath: other)] }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(cache), offeredAs: .canSweep))

    #expect(outcome.refusal == .kept(folder: "derivedData"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func cleansNothingWhenTheListCannotBeRead() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    var cleaner = sandbox.cleaner()
    cleaner.kept = { throw CocoaError(.fileReadCorruptFile) }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(cache), offeredAs: .canSweep))

    #expect(outcome.refusal == .keptUnreadable)
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func neverRunsAnOfficialCommandOverAKeptFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    var cleaner = sandbox.cleaner()
    cleaner.kept = { [sandbox.folder(cache)] }

    let outcome = await cleaner.clean(
      CleanItem(folder: sandbox.folder(cache), method: .officialCommand, offeredAs: .canSweep)
    )

    #expect(outcome.refusal == .kept(folder: "DerivedData"))
    #expect(sandbox.ran.all.isEmpty)
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func aLinkToAKeptFolderCannotCleanIt() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    let link = sandbox.folder("Shortcut")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.folder(cache))
    var cleaner = sandbox.cleaner()
    cleaner.kept = { [sandbox.folder(cache)] }

    let outcome = await cleaner.clean(CleanItem(folder: link, offeredAs: .canSweep))

    #expect(outcome.refusal == .kept(folder: "DerivedData"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func keepingThroughALinkKeepsTheRealFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    let link = sandbox.folder("Shortcut")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.folder(cache))
    let store = KeptFolders(file: sandbox.root.appending(path: "kept.json"))
    try store.keep(link)
    var cleaner = sandbox.cleaner()
    cleaner.kept = { try store.load() }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(cache), offeredAs: .canSweep))

    #expect(outcome.refusal == .kept(folder: "DerivedData"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }

  @Test func aKeptFolderSurvivesANewStoreAndARelaunch() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(cache)/app/build.o")
    let file = sandbox.root.appending(path: "kept.json")
    try KeptFolders(file: file).keep(sandbox.folder(cache))
    let relaunched = KeptFolders(file: file)
    var cleaner = sandbox.cleaner()
    cleaner.kept = { try relaunched.load() }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(cache), offeredAs: .canSweep))

    #expect(try relaunched.load().count == 1)
    #expect(outcome.refusal == .kept(folder: "DerivedData"))
    #expect(sandbox.exists("\(cache)/app/build.o"))
  }
}
