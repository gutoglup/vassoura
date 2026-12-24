import CoreServices
import Dependencies
import DependenciesMacros
import Foundation

/// A point in the history of changes of one volume.
public struct EventCursor: Equatable, Sendable {
  public var eventID: UInt64
  /// Identifies the volume's history: it changes when the history starts over.
  public var volume: String

  public init(eventID: UInt64, volume: String) {
    self.eventID = eventID
    self.volume = volume
  }
}

/// What changed below a folder since a cursor.
public struct FileChanges: Equatable, Sendable {
  /// Folders whose own contents changed, as names from the root.
  public var folders: Set<[String]>
  /// Folders where everything below has to be read again.
  public var subtrees: Set<[String]>
  /// Where the next reading starts.
  public var cursor: EventCursor

  public init(folders: Set<[String]> = [], subtrees: Set<[String]> = [], cursor: EventCursor) {
    self.folders = folders
    self.subtrees = subtrees
    self.cursor = cursor
  }
}

/// The history of changes macOS keeps (FSEvents).
@DependencyClient
public struct FileEventsClient: Sendable {
  /// The present moment for the volume of `root`, or `nil` if it keeps no history.
  public var cursor: @Sendable (_ root: URL) async -> EventCursor?
  /// What changed below `root` since `cursor`. `nil` if the history can't tell
  /// all of it: events were dropped, or it is another history.
  public var changes: @Sendable (_ root: URL, _ since: EventCursor) async -> FileChanges?
}

extension FileEventsClient: DependencyKey {
  public static let liveValue = Self(
    cursor: { FileEvents.cursor(for: $0) },
    changes: { root, since in
      // The app's own index changes on every update.
      let own = ScanIndex.defaultFile.deletingLastPathComponent()
      return await FileEvents.changes(below: root, since: since, ignoring: [own])
    }
  )

  public static let previewValue = Self(cursor: { _ in nil }, changes: { _, _ in nil })

  public static let testValue = Self()
}

extension DependencyValues {
  public var fileEvents: FileEventsClient {
    get { self[FileEventsClient.self] }
    set { self[FileEventsClient.self] = newValue }
  }
}

enum FileEvents {
  private static let lost = FSEventStreamEventFlags(
    kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
      | kFSEventStreamEventFlagEventIdsWrapped | kFSEventStreamEventFlagRootChanged
  )

  static func cursor(for root: URL) -> EventCursor? {
    var info = stat()
    guard lstat(root.path(percentEncoded: false), &info) == 0,
      let uuid = FSEventsCopyUUIDForDevice(info.st_dev),
      let volume = CFUUIDCreateString(nil, uuid) as String?
    else { return nil }
    return EventCursor(eventID: FSEventsGetCurrentEventId(), volume: volume)
  }

  static func changes(
    below root: URL, since: EventCursor, ignoring: [URL], timeout: Duration = .seconds(30)
  ) async -> FileChanges? {
    guard let now = cursor(for: root), now.volume == since.volume, since.eventID <= now.eventID else {
      return nil
    }
    let path = realPath(root)
    let collector = Collector(
      root: path, ignoring: ignoring.map(realPath), changes: FileChanges(cursor: now)
    )
    var context = FSEventStreamContext(
      version: 0, info: Unmanaged.passUnretained(collector).toOpaque(),
      retain: nil, release: nil, copyDescription: nil
    )
    guard let stream = FSEventStreamCreate(
      nil,
      { _, info, count, paths, flags, _ in
        guard let info else { return }
        let collector = Unmanaged<Collector>.fromOpaque(info).takeUnretainedValue()
        let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
        for (path, flag) in zip(paths, UnsafeBufferPointer(start: flags, count: count)) {
          collector.add(path, flag)
        }
      },
      &context, [path] as CFArray, since.eventID, 0,
      FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
    ) else { return nil }

    let queue = DispatchQueue(label: "vassoura.file-events")
    FSEventStreamSetDispatchQueue(stream, queue)
    defer {
      FSEventStreamStop(stream)
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
      // No callback runs after this, so the collector can go away.
      queue.sync {}
      withExtendedLifetime(collector) {}
    }
    guard FSEventStreamStart(stream) else { return nil }

    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline, !Task.isCancelled {
      if queue.sync(execute: { collector.isDone }) {
        return queue.sync { collector.isLost ? nil : collector.changes }
      }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return nil
  }

  /// FSEvents reports real paths, so links in the root's path are resolved.
  private static func realPath(_ url: URL) -> String {
    let path = url.path(percentEncoded: false)
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  /// Only touched on the stream's queue.
  final class Collector: @unchecked Sendable {
    private let root: [String]
    private let ignoring: [[String]]
    private(set) var changes: FileChanges
    private(set) var isDone = false
    private(set) var isLost = false

    init(root: String, ignoring: [String], changes: FileChanges) {
      self.root = Self.names(root)
      self.ignoring = ignoring.map(Self.names)
      self.changes = changes
    }

    func add(_ path: String, _ flags: FSEventStreamEventFlags) {
      if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone) != 0 {
        isDone = true
        return
      }
      if flags & FileEvents.lost != 0 {
        isLost = true
        return
      }
      let names = Self.names(path)
      let everythingBelow = flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0
      // Said of a folder above the root, it covers the root too.
      if everythingBelow, root.starts(with: names) {
        changes.subtrees.insert([])
        return
      }
      guard names.starts(with: root), !ignoring.contains(where: names.starts(with:)) else { return }
      let relative = Array(names.dropFirst(root.count))
      if everythingBelow {
        changes.subtrees.insert(relative)
      } else {
        changes.folders.insert(relative)
      }
    }

    private static func names(_ path: String) -> [String] {
      path.split(separator: "/").map(String.init)
    }
  }
}
