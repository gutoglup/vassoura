import Lottie
import SwiftUI

/// The broom's four moves. Drawn by `scripts/motion/build.py`.
public enum BroomMotion: String, CaseIterable, Sendable {
  /// Empty states.
  case idle = "broom-idle"
  /// A scan or a cleanup at work. Never the progress indicator.
  case sweeping = "broom-sweeping"
  /// Asking for Full Disk Access.
  case permission = "broom-permission"
  /// Space was freed.
  case done = "broom-done"

  var loops: Bool { self != .done }

  enum Playback: Equatable {
    /// The drawing shown with Reduce Motion, as a share of the animation.
    case still(Double)
    case paused
    case playing
  }

  func playback(reduceMotion: Bool, windowIsActive: Bool) -> Playback {
    if reduceMotion { return .still(self == .done ? 1 : 0) }
    return windowIsActive ? .playing : .paused
  }

  var playingMode: LottiePlaybackMode {
    if loops { return .playing(.fromProgress(0, toProgress: 1, loopMode: .loop)) }
    return .playing(.toProgress(1, loopMode: .playOnce))
  }

  var animation: LottieAnimation? {
    LottieAnimation.named(rawValue, bundle: .module)
  }
}

/// The top of an empty state: the broom above the title.
public struct BroomLabel: View {
  private let title: Text
  private let motion: BroomMotion

  public init(_ title: Text, motion: BroomMotion = .idle) {
    self.title = title
    self.motion = motion
  }

  public var body: some View {
    VStack(spacing: Spacing.medium) {
      BroomView(motion, size: 160)
      title
    }
  }
}

/// One of the broom's animations. Decoration: it says nothing VoiceOver needs.
public struct BroomView: View {
  private let motion: BroomMotion
  private let size: CGFloat
  private let isHeld: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.appearsActive) private var appearsActive

  /// `held` shows the still drawing, as Reduce Motion does.
  public init(_ motion: BroomMotion, size: CGFloat, held: Bool = false) {
    self.motion = motion
    self.size = size
    isHeld = held
  }

  public var body: some View {
    LottieView(animation: motion.animation)
      .playbackMode(mode)
      .resizable()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }

  private var mode: LottiePlaybackMode {
    switch motion.playback(reduceMotion: reduceMotion || isHeld, windowIsActive: appearsActive) {
    case let .still(progress): .paused(at: .progress(progress))
    case .paused: .paused(at: .currentFrame)
    case .playing: motion.playingMode
    }
  }
}
