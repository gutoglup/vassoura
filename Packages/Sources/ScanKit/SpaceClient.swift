import Dependencies
import DependenciesMacros
import Foundation

/// What was read about the space of the startup disk, for the explanation of
/// the used space. Each figure is `nil` when it could not be read.
public struct SpaceReading: Equatable, Sendable {
  public var volume: VolumeSpace?
  public var trashBytes: Int64?
  public var snapshotDates: [Date]?
  /// The Trash that was read, so that it can be opened.
  public var trashFolder: URL?

  public init(
    volume: VolumeSpace?, trashBytes: Int64?, snapshotDates: [Date]?, trashFolder: URL? = nil
  ) {
    self.volume = volume
    self.trashBytes = trashBytes
    self.snapshotDates = snapshotDates
    self.trashFolder = trashFolder
  }
}

/// Reads the Trash and the local Time Machine snapshots. Read only: nothing is
/// emptied, deleted or thinned.
@DependencyClient
public struct SpaceClient: Sendable {
  /// The bytes in the Trash folder at `trash`. `nil` when it cannot be read.
  public var trashBytes: @Sendable (_ trash: URL) -> Int64? = { _ in nil }
  /// The dates of the local snapshots. `nil` when `tmutil` cannot list them.
  public var snapshotDates: @Sendable () -> [Date]? = { nil }
}

extension SpaceClient: DependencyKey {
  public static let liveValue = Self(
    // A Trash that was never created holds nothing: that is known, not unavailable.
    trashBytes: { trash in
      FileManager.default.fileExists(atPath: trash.path) ? SpaceReader.allocatedBytes(in: trash) : 0
    },
    snapshotDates: { SpaceReader.localSnapshotDates() }
  )
  public static let previewValue = liveValue
  public static let testValue = Self()
}

extension DependencyValues {
  public var space: SpaceClient {
    get { self[SpaceClient.self] }
    set { self[SpaceClient.self] = newValue }
  }
}

/// The reads behind `SpaceClient`. Each one is a plain function, so the parsing
/// can be tested without the system.
enum SpaceReader {
  /// Allocated bytes of everything under `folder`. `nil` when the folder itself
  /// cannot be listed; items that cannot be read are skipped.
  static func allocatedBytes(in folder: URL) -> Int64? {
    let fileManager = FileManager.default
    guard (try? fileManager.contentsOfDirectory(atPath: folder.path)) != nil else { return nil }
    guard
      let walker = fileManager.enumerator(
        at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey],
        options: [], errorHandler: { _, _ in true })
    else { return nil }
    var total: Int64 = 0
    for case let url as URL in walker {
      let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
      if values?.isRegularFile == true {
        total += Int64(values?.totalFileAllocatedSize ?? 0)
      }
    }
    return total
  }

  /// The dates listed by `tmutil listlocalsnapshotdates /`, read only. `nil`
  /// when the tool cannot run or fails, as it may in a sandboxed build.
  static func localSnapshotDates() -> [Date]? {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/tmutil")
    process.arguments = ["listlocalsnapshotdates", "/"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = Pipe()
    do {
      try process.run()
    } catch {
      return nil
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return nil }
    return parseSnapshotDates(String(bytes: data, encoding: .utf8) ?? "")
  }

  /// Reads the lines like `2026-12-30-101500`. Other lines, such as the heading,
  /// are skipped.
  static func parseSnapshotDates(_ output: String) -> [Date] {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd-HHmmss"
    return output.split(whereSeparator: \.isNewline).compactMap { line in
      let text = line.trimmingCharacters(in: .whitespaces)
      guard text.count == 17 else { return nil }
      return formatter.date(from: text)
    }
  }
}
