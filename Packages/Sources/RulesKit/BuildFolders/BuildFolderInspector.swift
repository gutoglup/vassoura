import Foundation

/// Recognizes build folders by what they hold, never by their name, and reads
/// the project around them. It only reads.
///
/// Removing a folder takes everything in it, so a folder that holds anything
/// the build tool doesn't write is not recognized. That covers a build pointed
/// at a project's own folder, and builds with exported apps or results beside them.
struct BuildFolderInspector: Sendable {
  let git: Git?
  /// Projects don't live here, and what tools keep here is for the rules.
  var library = HomeFolder.real.appending(path: "Library", directoryHint: .isDirectory)

  /// What Xcode writes at the top of a derived data folder.
  private static let xcodeEntries: Set<String> = [
    "info.plist", "Build", "ModuleCache.noindex", "CompilationCache.noindex", "Index.noindex", "Logs",
    "SourcePackages", "SDKExplicitPrecompiledModules", "SDKStatCaches.noindex", "SwiftExplicitPrecompiledModules",
    "SymbolCache.noindex", ".DS_Store",
  ]

  /// What Swift Package Manager and SourceKit-LSP write at the top of `.build`,
  /// besides one folder per target platform.
  private static let swiftPMEntries: Set<String> = [
    "workspace-state.json", "artifacts", "checkouts", "repositories", "registry", "plugins", "prebuilts", "out",
    "apple", "index", "index-build", "debug", "release", "build.db", "manifest.db", "manifest.pif",
    "description.json", "debug.yaml", "release.yaml", "plugin-tools.yaml", "plugin-tools-description.json",
    "CACHEDIR.TAG", ".lock", ".buildSystem_debug", ".buildSystem_release", ".DS_Store",
  ]

  /// A target triple, such as `arm64-apple-macosx`.
  private static let platform = #"^(arm64|arm64e|x86_64|aarch64)(_32)?-(apple|unknown)-[a-z0-9.-]+$"#

  /// What Cargo writes at the top of `target`, besides one folder per target triple.
  private static let cargoEntries: Set<String> = [
    "CACHEDIR.TAG", ".rustc_info.json", "debug", "release", "doc", "tmp", ".DS_Store",
  ]

  /// The first lines Cargo writes in `CACHEDIR.TAG`, as the cache directory tag format defines them.
  private static let cargoTag = """
    Signature: 8a477f597d28d172789f06886806bc55
    # This file is a cache directory tag created by cargo.
    """

  /// What CocoaPods writes at the top of `Pods`, besides one folder per pod.
  private static let podsEntries: Set<String> = [
    "Manifest.lock", "Pods.xcodeproj", "Headers", "Local Podspecs", "Target Support Files", ".DS_Store",
  ]

  /// What Next.js writes at the top of its build folder (`.next` by default), as `next build`
  /// leaves it. `standalone` and `export` are left out: people ship or keep those.
  private static let nextEntries: Set<String> = [
    "BUILD_ID", "build-manifest.json", "app-build-manifest.json", "app-path-routes-manifest.json",
    "fallback-build-manifest.json", "middleware-build-manifest.json", "prerender-manifest.json",
    "routes-manifest.json", "required-server-files.json", "images-manifest.json",
    "react-loadable-manifest.json", "export-marker.json", "export-detail.json",
    "next-minimal-server.js.nft.json", "next-server.js.nft.json", "package.json",
    "server", "static", "cache", "types", "trace", "diagnostics", ".DS_Store",
  ]

  /// Lockfiles that pin the dependencies a Next.js build comes from.
  private static let lockfiles = [
    "package-lock.json", "npm-shrinkwrap.json", "pnpm-lock.yaml", "yarn.lock", "bun.lock", "bun.lockb",
  ]

  /// What `venv` and `uv venv` write at the top of a virtual environment. `bin`, `Scripts`
  /// and `lib` hold what the interpreter and installs put there.
  private static let venvEntries: Set<String> = [
    "pyvenv.cfg", "bin", "Scripts", "lib", "lib64", "include", ".gitignore", ".DS_Store",
  ]

  /// Lockfiles that pin the packages a virtual environment is installed from, and the
  /// tool that installs them again.
  private static let pythonLockfiles = ["uv.lock", "poetry.lock", "Pipfile.lock", "pdm.lock"]

  /// Quick enough to ask of every folder of a scan.
  func recognize(_ folder: URL) -> BuildProject.Tool? {
    // Most folders end here, at the price of a few lookups.
    if type(of: folder.appending(path: "ModuleCache.noindex")) == .typeDirectory {
      return isXcode(folder) ? .xcode : nil
    }
    if type(of: folder.appending(path: "workspace-state.json")) == .typeRegular {
      return isSwiftPM(folder) ? .swiftPM : nil
    }
    if type(of: folder.appending(path: "CACHEDIR.TAG")) == .typeRegular {
      return isRust(folder) ? .rust : nil
    }
    if type(of: folder.appending(path: "BUILD_ID")) == .typeRegular {
      return isNextJS(folder) ? .nextjs : nil
    }
    if type(of: folder.appending(path: "Manifest.lock")) == .typeRegular {
      return isCocoaPods(folder) ? .cocoapods : nil
    }
    if type(of: folder.appending(path: "pyvenv.cfg")) == .typeRegular {
      return isPython(folder) ? .python : nil
    }
    return nil
  }

  /// `nil` unless the folder is the build output of the project it is in.
  func inspect(_ folder: URL) -> BuildProject? {
    guard let tool = recognize(folder), let folder = resolved(folder), !isInLibrary(folder) else { return nil }
    let parent = folder.deletingLastPathComponent()
    let state = ProjectState(git: git)
    let repository = state.repository(of: parent)
    guard let top = resolved(repository?.top ?? parent) else { return nil }

    guard let evidence = evidence(of: tool, for: folder, in: top) else { return nil }

    // Committed files are not build output: building again may not bring them back.
    if repository != nil {
      let tracked = try? git?.output(
        ["--literal-pathspecs", "ls-files", "--", folder.lastPathComponent], in: parent
      )
      guard tracked?.isEmpty == true else { return nil }
    }

    let changes = state.changes(in: evidence.folder, repository: repository, tracked: evidence.tracked)
    let sources = state.newestSource(in: top) {
      $0.lastPathComponent == "node_modules" || recognize($0) != nil
    }
    let others = (repository?.activityFiles ?? []).compactMap(state.modified) + [lastBuild(of: folder, tool: tool)]
    let lastActive = sources.map { sources in (others.compactMap { $0 } + [sources]).max() ?? sources }

    let names = folder.pathComponents.dropFirst(top.pathComponents.count)
    let name = ([top.lastPathComponent] + names).joined(separator: "/")
    return BuildProject(tool: tool, name: name, lastActive: lastActive, changes: changes)
  }

  /// What git must know for the repository to be this project's.
  private func evidence(
    of tool: BuildProject.Tool, for folder: URL, in top: URL
  ) -> (folder: URL, tracked: String)? {
    let parent = folder.deletingLastPathComponent()
    switch tool {
    case .xcode:
      // It must be this project that built it: work in another says nothing here.
      guard let workspace = workspace(of: folder).flatMap(resolved), isInside(workspace, top) else { return nil }
      return (workspace.deletingLastPathComponent(), ".")
    case .swiftPM: return (parent, "Package.swift")
    case .rust: return (parent, "Cargo.toml")
    case .nextjs: return (parent, "package.json")
    case .cocoapods: return (parent, "Podfile.lock")
    case .python: return (parent, pythonLockfile(of: parent) ?? "pyproject.toml")
    }
  }

  // MARK: Contents

  private func isXcode(_ folder: URL) -> Bool {
    type(of: folder) == .typeDirectory
      && type(of: folder.appending(path: "Build")) == .typeDirectory
      && type(of: folder.appending(path: "info.plist")) == .typeRegular
      && workspace(of: folder) != nil
      && holdsOnly(folder) { name in
        // Xcode's own index of test runs. Results kept there by hand are not its.
        name == "TestResults"
          ? holdsOnly(folder.appending(path: name)) { ["metadata.db", ".DS_Store"].contains($0) }
          : Self.xcodeEntries.contains(name)
      }
  }

  private func isSwiftPM(_ folder: URL) -> Bool {
    guard type(of: folder) == .typeDirectory,
      type(of: folder.deletingLastPathComponent().appending(path: "Package.swift")) == .typeRegular,
      let data = try? Data(contentsOf: folder.appending(path: "workspace-state.json")),
      let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      state["object"] is [String: Any], state["version"] is Int
    else { return false }
    return holdsOnly(folder) {
      Self.swiftPMEntries.contains($0) || $0.range(of: Self.platform, options: .regularExpression) != nil
    }
  }

  /// Cargo's `target`: tagged by Cargo, with the `Cargo.toml` and `Cargo.lock` that
  /// say how to build it again. Without the lockfile, the build can't be repeated.
  private func isRust(_ folder: URL) -> Bool {
    let parent = folder.deletingLastPathComponent()
    guard type(of: folder) == .typeDirectory,
      type(of: parent.appending(path: "Cargo.toml")) == .typeRegular,
      type(of: parent.appending(path: "Cargo.lock")) == .typeRegular,
      let tag = try? String(contentsOf: folder.appending(path: "CACHEDIR.TAG"), encoding: .utf8),
      tag.hasPrefix(Self.cargoTag)
    else { return false }
    return holdsOnly(folder) {
      Self.cargoEntries.contains($0) || $0.range(of: Self.platform, options: .regularExpression) != nil
    }
  }

  /// Next.js's build folder: written by `next build`, for a project whose
  /// `package.json` names next, with a lockfile to repeat the build from.
  private func isNextJS(_ folder: URL) -> Bool {
    let parent = folder.deletingLastPathComponent()
    guard type(of: folder) == .typeDirectory,
      type(of: folder.appending(path: "routes-manifest.json")) == .typeRegular,
      namesNext(parent.appending(path: "package.json")),
      Self.lockfiles.contains(where: { type(of: parent.appending(path: $0)) == .typeRegular })
    else { return false }
    return holdsOnly(folder) { Self.nextEntries.contains($0) }
  }

  /// CocoaPods' `Pods`: written by `pod install`, beside the `Podfile` and the `Podfile.lock`
  /// it wrote. Its `Manifest.lock` is a copy of that lockfile, which is what makes it this install's.
  private func isCocoaPods(_ folder: URL) -> Bool {
    let project = folder.deletingLastPathComponent()
    guard type(of: folder) == .typeDirectory,
      type(of: project.appending(path: "Podfile")) == .typeRegular,
      type(of: project.appending(path: "Podfile.lock")) == .typeRegular,
      let lock = try? Data(contentsOf: project.appending(path: "Podfile.lock")),
      let manifest = try? Data(contentsOf: folder.appending(path: "Manifest.lock")),
      manifest == lock
    else { return false }
    let pods = podNames(in: lock)
    return holdsOnly(folder) { Self.podsEntries.contains($0) || pods.contains($0) }
  }

  /// The root name of each pod in the `PODS:` section of a `Podfile.lock`: `Pods` has a folder per pod.
  private func podNames(in lock: Data) -> Set<String> {
    guard let text = String(bytes: lock, encoding: .utf8) else { return [] }
    var names: Set<String> = []
    var inPods = false
    for line in text.split(separator: "\n") {
      guard line.hasPrefix(" ") else {
        inPods = line == "PODS:"
        continue
      }
      guard inPods, line.hasPrefix("  - ") else { continue }
      let entry = line.dropFirst(4).prefix { $0 != " " && $0 != ":" }
      if let root = entry.split(separator: "/").first { names.insert(String(root)) }
    }
    return names
  }

  /// A virtual environment: tagged by its `pyvenv.cfg`, in a project with a lockfile to
  /// install it again from. Its own tool brings it back.
  private func isPython(_ folder: URL) -> Bool {
    guard type(of: folder) == .typeDirectory,
      hasHome(folder.appending(path: "pyvenv.cfg")),
      pythonLockfile(of: folder.deletingLastPathComponent()) != nil
    else { return false }
    return holdsOnly(folder) { Self.venvEntries.contains($0) }
  }

  /// The first lockfile of `pythonLockfiles` that sits in the project.
  private func pythonLockfile(of project: URL) -> String? {
    Self.pythonLockfiles.first { type(of: project.appending(path: $0)) == .typeRegular }
  }

  /// Whether a `pyvenv.cfg` names the interpreter the environment was made from.
  private func hasHome(_ config: URL) -> Bool {
    guard let text = try? String(contentsOf: config, encoding: .utf8) else { return false }
    return text.split(separator: "\n").contains { line in
      let parts = line.split(separator: "=", maxSplits: 1)
      return parts.count == 2 && parts[0].trimmingCharacters(in: .whitespaces) == "home"
    }
  }

  /// Whether a `package.json` lists next as a dependency.
  private func namesNext(_ manifest: URL) -> Bool {
    guard let data = try? Data(contentsOf: manifest),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return false }
    return ["dependencies", "devDependencies"].contains { (json[$0] as? [String: Any])?["next"] != nil }
  }

  /// A folder that can't be listed holds who knows what.
  private func holdsOnly(_ folder: URL, _ isKnown: (String) -> Bool) -> Bool {
    let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
    return names?.allSatisfy(isKnown) == true
  }

  /// The workspace, project or package Xcode says it built here.
  private func workspace(of folder: URL) -> URL? {
    guard let path = info(of: folder)?["WorkspacePath"] as? String, path.hasPrefix("/") else { return nil }
    return URL(filePath: path)
  }

  private func info(of folder: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: folder.appending(path: "info.plist")) else { return nil }
    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
  }

  /// A recent build means the project is in use, even with no source changed.
  private func lastBuild(of folder: URL, tool: BuildProject.Tool) -> Date? {
    let state = ProjectState(git: git)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
    var dates = names.filter { $0 != ".DS_Store" }.compactMap { state.modified(folder.appending(path: $0)) }
    if tool == .xcode, let accessed = info(of: folder)?["LastAccessedDate"] as? Date { dates.append(accessed) }
    return dates.max()
  }

  // MARK: Paths

  /// The type of what is at the path itself: a link is a link.
  private func type(of url: URL) -> FileAttributeType? {
    var path = url.path(percentEncoded: false)
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    return (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
  }

  /// The path with every link followed. `nil` if it isn't there.
  private func resolved(_ url: URL) -> URL? {
    guard let real = realpath(url.path(percentEncoded: false), nil) else { return nil }
    defer { free(real) }
    return URL(filePath: String(cString: real))
  }

  private func isInside(_ url: URL, _ folder: URL) -> Bool {
    url.pathComponents.count > folder.pathComponents.count && url.pathComponents.starts(with: folder.pathComponents)
  }

  private func isInLibrary(_ folder: URL) -> Bool {
    guard let library = resolved(library) else { return false }
    return isInside(folder, library)
  }
}
