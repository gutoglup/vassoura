@testable import CleanKit
import Darwin
import Foundation
import Testing

extension Sandbox {
  /// Copies the file at `path` as a clone (`cp -c`), so both share their blocks.
  func clone(_ path: String, as other: String) throws {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/cp")
    process.arguments = ["-c", home.appending(path: path).path(percentEncoded: false),
                         home.appending(path: other).path(percentEncoded: false)]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
  }

  func status(_ path: String) -> stat {
    var info = stat()
    lstat(home.appending(path: path).path(percentEncoded: false), &info)
    return info
  }

  func fullPath(_ path: String) -> String {
    home.appending(path: path).path(percentEncoded: false)
  }
}

struct PrivateSizeTests {
  @Test func aFileWithoutCopiesIsWorthItsWholeSize() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("alone")

    let allocated = Int64(sandbox.status("alone").st_blocks) * 512

    #expect(PrivateSize.of(sandbox.fullPath("alone")) == allocated)
  }

  @Test func aCloneSharingItsBlocksIsWorthNothing() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("original")
    try sandbox.clone("original", as: "copy")

    let info = sandbox.status("copy")
    let freed = PrivateSize.freed(by: info, at: sandbox.fullPath("copy"), allocated: 8192)

    #expect(PrivateSize.of(sandbox.fullPath("copy")) == 0)
    #expect(PrivateSize.of(sandbox.fullPath("original")) == 0)
    #expect(freed == 0)
  }

  @Test func aHardLinkKeepsItsAllocatedSize() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("first")
    try FileManager.default.linkItem(at: sandbox.home.appending(path: "first"),
                                     to: sandbox.home.appending(path: "second"))

    let info = sandbox.status("first")
    let freed = PrivateSize.freed(by: info, at: sandbox.fullPath("first"), allocated: 8192)

    #expect(info.st_nlink == 2)
    #expect(freed == 8192)
  }
}
