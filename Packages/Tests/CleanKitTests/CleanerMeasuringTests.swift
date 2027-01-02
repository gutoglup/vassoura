@testable import CleanKit
import Foundation
import Testing

/// A folder that changes while Sweep measures it is kept, whichever way it is removed.
struct CleanerMeasuringTests {
  private let folderPath = "Library/Developer/Xcode/DerivedData"

  /// A value that the app check and the test both read and write.
  private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?
    var value: String? {
      get { lock.withLock { stored } }
      set { lock.withLock { stored = newValue } }
    }
  }

  @Test func anAppThatStartsWhileMeasuringKeepsTheFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(folderPath)/a")
    let running = Flag()
    var cleaner = sandbox.cleaner()
    cleaner.apps = RunningApps { _ in running.value }
    cleaner.afterMeasuring = { _ in running.value = "Xcode" }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(folderPath), offeredAs: .canSweep))

    #expect(outcome.refusal?.message == CleanRefusal.appRunning("Xcode").message)
    #expect(sandbox.exists("\(folderPath)/a"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }

  /// The folder is replaced by a new one at the same path, with another file in it.
  @Test(arguments: [CleanMethod.trash, .deletePermanently])
  func aFolderReplacedAtTheSamePathWhileMeasuredIsKept(method: CleanMethod) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(folderPath)/a")
    var cleaner = sandbox.cleaner()
    cleaner.afterMeasuring = { url in
      try? FileManager.default.removeItem(at: url)
      try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      try? Data("new".utf8).write(to: url.appending(path: "b"))
    }

    let outcome = await cleaner.clean(
      CleanItem(folder: sandbox.folder(folderPath), method: method, offeredAs: .canSweep))

    #expect(outcome.refusal == .changedWhileMeasured)
    #expect(sandbox.exists("\(folderPath)/b"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }

  /// The folder is replaced by a link to another folder. The link's target stays.
  @Test(arguments: [CleanMethod.trash, .deletePermanently])
  func aFolderReplacedByALinkWhileMeasuredIsKeptAndTheTargetUntouched(method: CleanMethod) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(folderPath)/a")
    let target = sandbox.root.appending(path: "target", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try Data("kept".utf8).write(to: target.appending(path: "c"))
    var cleaner = sandbox.cleaner()
    cleaner.afterMeasuring = { url in
      try? FileManager.default.removeItem(at: url)
      try? FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
    }

    let outcome = await cleaner.clean(
      CleanItem(folder: sandbox.folder(folderPath), method: method, offeredAs: .canSweep))

    #expect(outcome.refusal == .changedWhileMeasured)
    #expect(FileManager.default.fileExists(atPath: target.appending(path: "c").path(percentEncoded: false)))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }
}
