import Foundation
import ScanKit

/// What the app's search of the scan found.
extension FoldersFeature.State {
  /// A search is starting. A project may have changed since: forget until it is read again.
  mutating func forgetProjects() {
    let inspected = projects
    let builds = buildProjects
    sweepable?.removeAll { inspected[$0.path] != nil || builds[$0.path] != nil }
    projects = [:]
    buildProjects = [:]
    isInspectingProjects = true
    FoldersFeature().rebuild(&self)
  }
}
