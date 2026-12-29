import Foundation
import Testing

@testable import LogKit

struct ModuleLogTests {
  private enum Failure: Error {
    case unreadable(path: String)
  }

  @Test func theSummaryOfAnErrorNamesNoFile() {
    let path = "/Users/someone/Secret Project"
    let errors: [any Error] = [
      CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: path]),
      Failure.unreadable(path: path),
    ]

    for error in errors {
      #expect(!ModuleLog.summary(of: error).contains("Secret"))
    }
  }

  @Test func theSummaryKeepsTheTypeAndTheCode() {
    #expect(ModuleLog.summary(of: CocoaError(.fileReadNoPermission)) == "NSCocoaErrorDomain 257")
  }
}
