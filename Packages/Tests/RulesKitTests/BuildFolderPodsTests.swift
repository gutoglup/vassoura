import Foundation
@testable import RulesKit
import Testing

/// CocoaPods' `Pods`, as `pod install` leaves it beside the `Podfile` and its lockfile.
extension BuildFolderSandbox {
  /// Turns the project into a CocoaPods one, installed with SnapKit.
  func podsApp() throws {
    let lock = "PODS:\n  - SnapKit (5.7.1)\n\nDEPENDENCIES:\n  - SnapKit (~> 5.7)\n"
    try write("Podfile", "platform :ios, '13.0'\npod 'SnapKit'\n")
    try write("Podfile.lock", lock)
    try write(".gitignore", "Pods/\n")
    try write("App/main.swift", "print(\"hello\")\n")
    try write("Pods/Manifest.lock", lock)
    try write("Pods/Pods.xcodeproj/project.pbxproj", "1\n")
    try write("Pods/Headers/Public/SnapKit/SnapKit.h", "1\n")
    try write("Pods/SnapKit/Sources/Constraint.swift", "1\n")
    try write("Pods/Target Support Files/Pods-App/Pods-App.release.xcconfig", "1\n")
  }

  /// Turns a good `Pods` into a look-alike.
  func spoilPods(_ flaw: String) throws {
    let pods = folder("Pods")
    switch flaw {
    case "no Podfile": try FileManager.default.removeItem(at: project.appending(path: "Podfile"))
    case "no Podfile.lock": try FileManager.default.removeItem(at: project.appending(path: "Podfile.lock"))
    case "another lockfile": try write("Pods/Manifest.lock", "PODS:\n  - Other (1.0)\n")
    case "an unknown pod": try write("Pods/Unknown/Unknown.m", "1\n")
    case "a file of its own": try write("Pods/notes.txt", "1\n")
    case "a link":
      try FileManager.default.removeItem(at: pods)
      try FileManager.default.createSymbolicLink(at: pods, withDestinationURL: folder("App"))
    default: try FileManager.default.removeItem(at: pods.appending(path: "Manifest.lock"))
    }
  }
}

struct CocoaPodsBuildFolderTests {
  @Test func aQuietCleanPodsFolderCanBeSwept() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.podsApp()
    try sandbox.commit()
    try sandbox.age()

    let build = try #require(sandbox.inspector.inspect(sandbox.folder("Pods")))

    #expect(build.tool == .cocoapods)
    #expect(build.name == "app/Pods")
    #expect(build.verdict(now: .now).status == .canSweep)
    #expect(build.verdict(now: .now).ruleID == "cocoapods.build-folder")
  }

  /// The name says nothing: a folder without CocoaPods' evidence is not its `Pods`.
  @Test(arguments: [
    "no Podfile", "no Podfile.lock", "another lockfile", "an unknown pod", "a file of its own", "a link",
    "no Manifest.lock",
  ])
  func neverRecognizesALookAlikeOfPods(flaw: String) throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.podsApp()
    let folder = sandbox.folder("Pods")
    #expect(sandbox.inspector.recognize(folder) == .cocoapods)

    try sandbox.spoilPods(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func neverSuggestsPodsCommittedToGit() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.podsApp()
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-f", "-A"])
    try sandbox.run(["commit", "-qm", "init"])
    try sandbox.age()

    #expect(sandbox.inspector.inspect(sandbox.folder("Pods")) == nil)
  }

  @Test func neverSuggestsAProjectWithUncommittedChanges() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.podsApp()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("App/app.swift", "print('bye')")

    let build = try #require(sandbox.inspector.inspect(sandbox.folder("Pods")))
    #expect(build.changes == .notTracked || build.changes == .uncommitted)
    #expect(build.verdict(now: .now).status == .review)
  }

  @Test func neverSuggestsAProjectWithRecentWork() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.podsApp()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("App/app.swift", "print('bye')")
    try sandbox.run(["add", "-A"])
    try sandbox.run(["commit", "-qm", "work"])

    let build = try #require(sandbox.inspector.inspect(sandbox.folder("Pods")))
    #expect(build.verdict(now: .now).status == .review)
  }
}
