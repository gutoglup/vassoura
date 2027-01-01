import CleanKit
import DesignSystem
import Foundation
import RulesKit
import ScanKit

extension FoldersFeature {
  public struct Row: Equatable, Identifiable, Sendable {
    public var path: Path
    public var url: URL
    public var sizeInBytes: Int64
    public var lastUsed: Date?
    public var verdict: FolderVerdict
    public var project: NodeProject?
    public var buildProject: BuildProject?
    public var isExpandable: Bool
    public var isExpanded: Bool
    /// Set for the short time a row takes to come or go.
    public var motion: RowMotion?
    public var isUnreadable = false
    /// Its contents couldn't be loaded, which is not the same as having none.
    public var loadFailed = false
    /// The person kept this folder for good, so it is never suggested.
    public var isKept = false

    public var id: Path { path }
    public var name: String { path.last ?? "" }
    public var depth: Int { path.count - 1 }
  }
}
