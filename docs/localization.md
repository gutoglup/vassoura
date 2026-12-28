# Localization: semantic keys and generated symbols

Decided on 2026-12-27 for [issue #131](https://github.com/gutoglup/vassoura/issues/131):
**use the symbols Xcode generates from string catalogs.** A module that moves to
semantic keys gets its own catalog, as a package resource, and its code names
the symbol instead of the key. The convention is in
[CONTRIBUTING.md](../CONTRIBUTING.md#localization).

## The spike

`CleanKit` moved first: its 15 messages are shown by the app, the nightly agent
and the command line tool. Measured with Xcode 27.3 (Swift 6.4.4) on macOS 26.6,
in English and in Portuguese, with temporary code that printed the messages and
quit before any scan or cleanup:

| Build | How it was run | Result |
| --- | --- | --- |
| Direct download | Release, `AppIconDirect`, no sandbox | Resolves |
| Sandboxed | Release with `ENABLE_APP_SANDBOX = YES` | Resolves |
| Launch agent | Both builds above, `--nightly-cleanup`, empty environment, from `/` | Resolves |
| Command line tool | `swift build -c release`, also through a symbolic link | Resolves |

Not tried:

- the agent started by `launchd` through `SMAppService`, at load or at its hour;
- builds signed with Developer ID or for the App Store. The test copies were
  signed again ad hoc without the hardened runtime, which in an ad hoc build
  refuses to load Lottie (also without this change);
- the screens themselves: nothing was opened.

## What follows

Every module has since moved, and `check.py` refuses a key that is not semantic
or that no code uses.

- **Symbols are `internal` to their module**, as reported. Each module has its own
  catalog. A `common.` key shared by modules will need a module with public
  accessors.
- **The compiler does not report the keys behind symbols.** A wrong key fails the
  build, but `check.py` finds unused ones by looking for `.symbolName` in the
  module's sources.
- **A literal key reads the app's catalog.** `check.py` refuses a literal that
  names a key of a module's catalog.
- **The command line tool needs the module's bundle beside it**
  (`VassouraKit_CleanKit.bundle`), as it already needs the one of `RulesKit`.
  Without it, it stops with an error.
- **The command line tool stays in English.** It used to show the keys, which
  were the English text. A catalog of its own would follow the Mac's language, so
  the tool asks for English when it starts.
- **Building with `ENABLE_APP_SANDBOX=YES` on the command line does not work**:
  it sandboxes the macro plugins too. Set it in `Config/App.xcconfig`.
