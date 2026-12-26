import Foundation
@testable import RulesKit
import Testing

struct HomeFolderTests {
  private let person = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
  private let container = URL(
    filePath: "/Users/someone/Library/Containers/io.example.app/Data", directoryHint: .isDirectory
  )

  @Test func theSandboxAsksTheAccountNotTheProcess() {
    #expect(HomeFolder.resolve(isSandboxed: true, account: person, process: container) == person)
    #expect(HomeFolder.resolve(isSandboxed: false, account: person, process: container) == container)
  }

  @Test func userDataIsThePersonsFoldersInTheSandboxToo() {
    let home = HomeFolder.resolve(isSandboxed: true, account: person, process: container)
    let folders = UserData.folders(home: home).map { $0.path(percentEncoded: false) }
    #expect(folders.contains { $0.hasPrefix("/Users/someone/Documents") })
    #expect(!folders.contains { $0.contains("io.example.app") })
  }
}
