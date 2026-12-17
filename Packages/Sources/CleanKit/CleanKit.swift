/// The only module allowed to remove anything.
///
/// Phase 1 adds Trash-first removal, official cleanup commands
/// (`xcrun simctl`, `npm cache clean`…), protected folders and the history
/// of what was cleaned.
public enum CleanKit {}
