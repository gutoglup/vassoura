import Foundation
@testable import RulesKit
import Testing

/// Builds throwaway projects, with their build folders, in the temporary folder.
struct BuildFolderSandbox {
  let root = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-build-\(UUID().uuidString)", directoryHint: .isDirectory)
  let git: Git
  var project: URL { root.appending(path: "app", directoryHint: .isDirectory) }
  var inspector: BuildFolderInspector { BuildFolderInspector(git: git) }
  static let old = Date(timeIntervalSinceNow: -200 * 86_400)

  func folder(_ path: String) -> URL { project.appending(path: path, directoryHint: .isDirectory) }

  init() throws {
    git = try #require(Git.installed())
    try write("App.xcodeproj/project.pbxproj", "1")
    try write("Package.swift", "// swift-tools-version: 6.2")
    try write("Sources/main.swift", "1")
    try write(".gitignore", "build/\n.build/\nout/\ntarget/\n")
  }

  func write(_ path: String, _ text: String) throws {
    let file = project.appending(path: path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }

  func makeFolder(_ path: String) throws {
    try FileManager.default.createDirectory(at: folder(path), withIntermediateDirectories: true)
  }

  /// What `xcodebuild -derivedDataPath` leaves.
  func derivedData(_ path: String, workspace: URL? = nil) throws {
    try makeFolder("\(path)/ModuleCache.noindex")
    try write("\(path)/Build/Products/Debug/App.o", "1")
    let info: [String: Any] = [
      "WorkspacePath": (workspace ?? project.appending(path: "App.xcodeproj")).path(percentEncoded: false),
      "LastAccessedDate": Self.old,
    ]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
      .write(to: folder(path).appending(path: "info.plist"))
  }

  /// What `swift build` leaves.
  func swiftBuild(_ path: String = ".build") throws {
    try write("\(path)/workspace-state.json", #"{"object":{"dependencies":[]},"version":7}"#)
    try write("\(path)/arm64-apple-macosx/debug/App.o", "1")
    try FileManager.default.createSymbolicLink(
      atPath: folder(path).appending(path: "debug").path(percentEncoded: false),
      withDestinationPath: "arm64-apple-macosx/debug"
    )
  }

  /// Turns the project into a Cargo one, with what `cargo build` leaves in `target`.
  func cargo(_ path: String = "target") throws {
    try write("Cargo.toml", "[package]\nname = \"app\"")
    try write("Cargo.lock", "version = 4")
    let tag = "Signature: 8a477f597d28d172789f06886806bc55\n# This file is a cache directory tag created by cargo.\n"
    try write("\(path)/CACHEDIR.TAG", tag)
    try write("\(path)/.rustc_info.json", "{}")
    try write("\(path)/debug/app", "1")
    try write("\(path)/aarch64-apple-darwin/release/app", "1")
  }

  /// Turns a good Cargo target folder into a look-alike.
  func spoilCargo(_ flaw: String, path: String = "target") throws {
    let folder = folder(path)
    switch flaw {
    case "no Cargo.toml": try FileManager.default.removeItem(at: project.appending(path: "Cargo.toml"))
    case "no Cargo.lock": try FileManager.default.removeItem(at: project.appending(path: "Cargo.lock"))
    case "no tag": try FileManager.default.removeItem(at: folder.appending(path: "CACHEDIR.TAG"))
    case "other tag": try write("\(path)/CACHEDIR.TAG", "Signature: 00000000\n")
    case "a source file": try write("\(path)/main.rs", "1")
    case "an exported app": try write("\(path)/app.dmg", "1")
    case "a link":
      try FileManager.default.removeItem(at: folder)
      try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: self.folder("Sources"))
    default: try write("\(path)/notes.txt", "1")
    }
  }

  /// Turns a good derived data folder into a look-alike.
  func spoil(_ flaw: String) throws {
    let folder = folder("build")
    func remove(_ name: String) throws { try FileManager.default.removeItem(at: folder.appending(path: name)) }
    if flaw.hasPrefix("no ") && flaw != "no WorkspacePath" { return try remove(String(flaw.dropFirst(3))) }
    switch flaw {
    case "no WorkspacePath":
      try write("build/info.plist", "<plist version=\"1.0\"><dict/></plist>")
    case "not a plist": try write("build/info.plist", "{{{")
    case "Build is a file":
      try remove("Build")
      try write("build/Build", "1")
    case "linked Build":
      try remove("Build")
      try FileManager.default.createSymbolicLink(
        at: folder.appending(path: "Build"), withDestinationURL: self.folder("Sources")
      )
    case "a source file": try write("build/main.swift", "1")
    case "an exported app": try write("build/App.dmg", "1")
    case "results by hand": try write("build/TestResults/run.xcresult/Info.plist", "1")
    default: try makeFolder("build/.git")
    }
  }

  func commit() throws {
    try run(["init", "-q"])
    try run(["add", "-A"])
    try run(["commit", "-qm", "init"])
  }

  func run(_ arguments: [String]) throws {
    _ = try git.output(
      arguments, in: project,
      overrides: ["user.name=t", "user.email=t@example.com", "commit.gpgsign=false"]
    )
  }

  /// Makes everything, git's files included, look untouched for months.
  func age() throws {
    let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
    // `lutimes` dates a link itself, not where it leads.
    let time = timeval(tv_sec: Int(Self.old.timeIntervalSince1970), tv_usec: 0)
    for case let url as URL in files {
      #expect(lutimes(url.path(percentEncoded: false), [time, time]) == 0)
    }
  }

  func cleanUp() {
    try? FileManager.default.removeItem(at: root)
  }
}
