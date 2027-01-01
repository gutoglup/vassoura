@testable import CleanKit
import Foundation
@testable import RulesKit
import Testing

/// Large files picked by hand. Everything happens in a throwaway home, and
/// permanent deletion fails the test.
struct PickedFileTests {
  private func picker(_ sandbox: Sandbox) -> Cleaner {
    var cleaner = sandbox.cleaner()
    cleaner.delete = { Issue.record("Deleted for good: \($0)") }
    return cleaner
  }

  private func refusal(_ cleaner: Cleaner, _ file: URL, root: URL) -> CleanRefusal? {
    do {
      _ = try cleaner.reviewFile(file, scanRoot: root)
      return nil
    } catch {
      return error
    }
  }

  @Test func movesALargeFileToTheTrashAndRecordsIt() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Downloads/movie.mov")
    let cleaner = picker(sandbox)

    let review = try cleaner.reviewFile(sandbox.folder("Downloads/movie.mov"), scanRoot: sandbox.home)
    #expect(review.sizeInBytes >= 4096)
    #expect(!review.hasOtherNames)
    #expect(sandbox.exists("Downloads/movie.mov"), "Asking moves nothing")

    let outcome = await cleaner.trashFile(review)

    #expect(outcome.refusal == nil)
    #expect(outcome.item.method == .trash)
    #expect(outcome.trashedBytes == review.sizeInBytes)
    #expect(!sandbox.exists("Downloads/movie.mov"))
    #expect(outcome.trashed != nil)
  }

  @Test func keepsAFileInAProtectedPlace() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Documents/archive.zip")

    let found = refusal(picker(sandbox), sandbox.folder("Documents/archive.zip"), root: sandbox.home)

    #expect([CleanRefusal.protected, .userData].contains(found ?? .missing))
    #expect(sandbox.exists("Documents/archive.zip"))
  }

  @Test func neverMovesALink() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let real = try sandbox.file("Downloads/real.mov")
    let alias = sandbox.folder("Downloads/alias.mov")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)

    #expect(refusal(picker(sandbox), alias, root: sandbox.home) == .symbolicLink)
    #expect(sandbox.exists("Downloads/real.mov"))
  }

  @Test func refusesAFileChangedAfterTheConfirmation() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let file = try sandbox.file("Downloads/movie.mov")
    let cleaner = picker(sandbox)
    let review = try cleaner.reviewFile(file, scanRoot: sandbox.home)

    try Data(repeating: 2, count: 8192).write(to: file)
    let outcome = await cleaner.trashFile(review)

    #expect(outcome.refusal == .changedSinceReview)
    #expect(sandbox.exists("Downloads/movie.mov"))
    #expect(outcome.trashedBytes == 0)
  }

  @Test func neverMovesAFileInsideAPackage() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Downloads/Machine.vmwarevm/disk.img")

    let inside = sandbox.folder("Downloads/Machine.vmwarevm/disk.img")
    #expect(refusal(picker(sandbox), inside, root: sandbox.home) == .protected)
    #expect(sandbox.exists("Downloads/Machine.vmwarevm/disk.img"))
  }

  @Test func neverMovesAFileOutsideTheScannedFolder() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Downloads/movie.mov")

    let music = sandbox.folder("Music")
    #expect(refusal(picker(sandbox), sandbox.folder("Downloads/movie.mov"), root: music) == .wholeFolder)
  }

  @Test func neverMovesAFileOnAnotherDisk() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Downloads/movie.mov")
    var cleaner = picker(sandbox)
    cleaner.device = { $0.lastPathComponent == "movie.mov" ? 2 : 1 }

    #expect(refusal(cleaner, sandbox.folder("Downloads/movie.mov"), root: sandbox.home) == .otherVolume)
    #expect(sandbox.exists("Downloads/movie.mov"))
  }

  @Test func moveOnlyTheNameChosenWhenAFileHasAnotherName() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let file = try sandbox.file("Downloads/movie.mov")
    try FileManager.default.linkItem(at: file, to: sandbox.folder("Downloads/copy.mov"))
    let cleaner = picker(sandbox)

    let review = try cleaner.reviewFile(file, scanRoot: sandbox.home)
    #expect(review.hasOtherNames)
    let outcome = await cleaner.trashFile(review)

    #expect(outcome.refusal == nil)
    #expect(!sandbox.exists("Downloads/movie.mov"))
    #expect(sandbox.exists("Downloads/copy.mov"), "The other name keeps the data")
  }
}
