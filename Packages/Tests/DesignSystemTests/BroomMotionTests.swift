@testable import DesignSystem
import Testing

struct BroomMotionTests {
  @Test(arguments: BroomMotion.allCases)
  func everyMoveLoads(_ motion: BroomMotion) throws {
    let animation = try #require(motion.animation)
    #expect(animation.duration > 1)
  }

  @Test(arguments: BroomMotion.allCases)
  func holdsStillWithReduceMotion(_ motion: BroomMotion) {
    #expect(motion.playback(reduceMotion: true, windowIsActive: true) == .still(motion == .done ? 1 : 0))
    #expect(motion.playback(reduceMotion: false, windowIsActive: false) == .paused)
    #expect(motion.playback(reduceMotion: false, windowIsActive: true) == .playing)
  }

  @Test func onlyTheResultPlaysOnce() {
    #expect(BroomMotion.allCases.filter { !$0.loops } == [.done])
  }
}
