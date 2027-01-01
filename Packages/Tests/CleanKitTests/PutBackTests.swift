@testable import CleanKit
import Foundation
import Testing

/// Put back works on the real disk, in a throwaway folder: the Trash is a folder here.
struct PutBackTests {
  let root = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-putback-\(UUID().uuidString)", directoryHint: .isDirectory)
  var home: URL { root.appending(path: "home", directoryHint: .isDirectory) }
  var trash: URL { root.appending(path: "trash", directoryHint: .isDirectory) }

  init() throws {
    try FileManager.default.createDirectory(at: home.appending(path: "work"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
  }

  func cleanUp() { try? FileManager.default.removeItem(at: root) }

  var history: CleanHistory { CleanHistory(file: root.appending(path: "history.jsonl")) }

  /// Makes `home/work/build`, moves it to the Trash and returns the record the app would write.
  func trashed(name: String = "build", trashName: String = "build") throws -> CleanRecord {
    let original = home.appending(path: "work/\(name)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 100).write(to: original.appending(path: "a"))
    let identity = try #require(FileIdentity(path: original.path(percentEncoded: false)))
    let target = trash.appending(path: trashName, directoryHint: .isDirectory)
    try FileManager.default.moveItem(at: original, to: target)
    return CleanRecord(
      date: Date(), path: original.path(percentEncoded: false), result: .movedToTrash,
      freedBytes: 0, trashedBytes: 100, note: nil,
      trashed: TrashedItem(
        trashPath: target.path(percentEncoded: false), device: identity.device, fileID: identity.fileID))
  }

  /// The refusal, or `nil` when it was put back.
  func putBack(_ record: CleanRecord) -> PutBackRefusal? {
    switch PutBack(boundary: home.path(percentEncoded: false)).perform(record) {
    case .success: nil
    case .failure(let refusal): refusal
    }
  }

  @Test func putsBack() throws {
    defer { cleanUp() }
    let record = try trashed()

    #expect(putBack(record) == nil)
    #expect(FileManager.default.fileExists(atPath: record.path))
  }

  @Test func neverOverwritesWhatIsAtThePlace() throws {
    defer { cleanUp() }
    let record = try trashed()
    try FileManager.default.createDirectory(atPath: record.path, withIntermediateDirectories: true)

    #expect(putBack(record) == .placeTaken)
    #expect(FileManager.default.fileExists(atPath: try #require(record.trashed).trashPath))
  }

  @Test func refusesWhenTheTrashWasEmptied() throws {
    defer { cleanUp() }
    let record = try trashed()
    try FileManager.default.removeItem(atPath: try #require(record.trashed).trashPath)

    #expect(putBack(record) == .trashEmptied)
  }

  @Test func refusesAnotherItemWithTheSameName() throws {
    defer { cleanUp() }
    let record = try trashed()
    let path = try #require(record.trashed).trashPath
    try FileManager.default.removeItem(atPath: path)
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)

    #expect(putBack(record) == .changedInTrash)
  }

  @Test func refusesWhenTheParentIsGone() throws {
    defer { cleanUp() }
    let record = try trashed()
    try FileManager.default.removeItem(at: home.appending(path: "work"))

    #expect(putBack(record) == .parentMissing)
  }

  @Test func refusesWhenTheParentIsALink() throws {
    defer { cleanUp() }
    let record = try trashed()
    let work = home.appending(path: "work")
    try FileManager.default.removeItem(at: work)
    try FileManager.default.createSymbolicLink(at: work, withDestinationURL: trash)

    #expect(putBack(record) == .throughLink)
  }

  @Test func refusesWhenAnAncestorIsALink() throws {
    defer { cleanUp() }
    var record = try trashed()
    let real = home.appending(path: "real", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: real.appending(path: "work"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: home.appending(path: "link"), withDestinationURL: real)
    record.path = home.appending(path: "link/work/build", directoryHint: .isDirectory).path(percentEncoded: false)

    #expect(putBack(record) == .throughLink)
  }

  @Test func refusesAnOldRecordWithoutIdentity() throws {
    defer { cleanUp() }
    var record = try trashed()
    record.trashed = nil

    #expect(putBack(record) == .notRecorded)
  }

  @Test func oldHistoryLinesStillLoad() throws {
    defer { cleanUp() }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let line = #"{"date":0,"path":"/x","result":"movedToTrash","freedBytes":0,"trashedBytes":5}"#
    try Data((line + "\n").utf8).write(to: root.appending(path: "history.jsonl"))

    let records = try history.records()
    #expect(records.count == 1)
    #expect(records.first?.trashed == nil)
  }

  @Test func aDamagedLineIsSkippedAndTheOthersLoad() throws {
    defer { cleanUp() }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let good = #"{"date":0,"path":"/x","result":"movedToTrash","freedBytes":0,"trashedBytes":5}"#
    let other = #"{"date":0,"path":"/z","result":"deletedPermanently","freedBytes":0,"trashedBytes":0}"#
    let damaged = #"{"date":0,"path":"/y","result":"mov"#
    try Data([good, damaged, other].joined(separator: "\n").appending("\n").utf8)
      .write(to: root.appending(path: "history.jsonl"))

    let records = try history.records()
    #expect(records.map(\.result) == [.deletedPermanently, .movedToTrash])
  }

  // MARK: Another volume

  /// A folder on a volume other than the boot one, from `VASSOURA_TEST_VOLUME`.
  /// Its own Trash is used, as the app does. Without it, these tests are skipped.
  static let otherVolume = ProcessInfo.processInfo.environment["VASSOURA_TEST_VOLUME"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

  /// A new folder `work/` on the other volume, removed by the caller.
  func makeOnOtherVolume() throws -> URL {
    let volume = try #require(Self.otherVolume)
    let root = volume.appending(path: "vassoura-putback-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root.appending(path: "work"), withIntermediateDirectories: true)
    return root
  }

  /// Moves `root/work/build` to the Trash of its volume, as the app does, and returns the record.
  func trashedBySystem(in root: URL) throws -> CleanRecord {
    let original = root.appending(path: "work/build", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 100).write(to: original.appending(path: "a"))
    let identity = try #require(FileIdentity(path: original.path(percentEncoded: false)))
    var inTrash: NSURL?
    try FileManager.default.trashItem(at: original, resultingItemURL: &inTrash)
    let trashed = try #require(inTrash as URL?)
    return CleanRecord(
      date: Date(), path: original.path(percentEncoded: false), result: .movedToTrash,
      freedBytes: 0, trashedBytes: 100, note: nil,
      trashed: TrashedItem(
        trashPath: trashed.path(percentEncoded: false), device: identity.device, fileID: identity.fileID))
  }

  /// The refusal, or `nil` when it was put back. The app's own boundary is used: home.
  func putBackWithTheAppBoundary(_ record: CleanRecord) -> PutBackRefusal? {
    switch PutBack().perform(record) {
    case .success: nil
    case .failure(let refusal): refusal
    }
  }

  @Test(.enabled(if: PutBackTests.otherVolume != nil, "Needs VASSOURA_TEST_VOLUME"))
  func putsBackOnAnotherVolume() throws {
    let root = try makeOnOtherVolume()
    defer { try? FileManager.default.removeItem(at: root) }
    let record = try trashedBySystem(in: root)

    #expect(putBackWithTheAppBoundary(record) == nil)
    #expect(FileManager.default.fileExists(atPath: record.path))
  }

  @Test(.enabled(if: PutBackTests.otherVolume != nil, "Needs VASSOURA_TEST_VOLUME"))
  func refusesAnAncestorLinkOnAnotherVolume() throws {
    let root = try makeOnOtherVolume()
    defer { try? FileManager.default.removeItem(at: root) }
    var record = try trashedBySystem(in: root)
    defer { try? FileManager.default.removeItem(atPath: record.trashed?.trashPath ?? "") }
    let real = root.appending(path: "real", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: real.appending(path: "work"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: root.appending(path: "link"), withDestinationURL: real)
    record.path = root.appending(path: "link/work/build", directoryHint: .isDirectory).path(percentEncoded: false)

    #expect(putBackWithTheAppBoundary(record) == .throughLink)
    #expect(FileManager.default.fileExists(atPath: try #require(record.trashed).trashPath))
  }
}
