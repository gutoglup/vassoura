# Vassoura

macOS cleaner in Swift 6, SwiftUI and The Composable Architecture. Rules for
contributing are in `CONTRIBUTING.md`; read it before changing code.

## Where things are

`Packages/Sources/<module>`, with tests in `Packages/Tests/<module>Tests`.
Features depend on kits; kits never depend on features or SwiftUI.

| Module | What it holds |
| --- | --- |
| `AppFeature` | Screens and reducers |
| `DesignSystem` | Colors, type, rows, badges, broom animations |
| `ScanKit` | Disk scan, index, scan history |
| `RulesKit` | Rules for known folders (`Resources/rules-*.json`) |
| `CleanKit` | Trash, official commands, protection, cleanup history |
| `FolderAccessKit`, `DiskAccessKit` | Picked folders, Full Disk Access |
| `ClassifierKit`, `SecretsKit` | AI providers, keys |
| `AutomationKit`, `AlertKit`, `RunnerKit` | Scheduled cleanup, notifications, CI runner |
| `CommandKit`, `VassouraCLI` | Command line and MCP server |
| `BlockingKit` | Executor for work that blocks its thread |
| `LogKit` | Logging by module; never keys, names or paths |

## Keep the context small

Everything read stays in the context and is paid for again on every turn.

- Search first (Grep), then read only the part you need. Don't `cat` several
  source files in one command.
- Never read a `Localizable.xcstrings` whole: some are hundreds of KB. Search
  for the key and read around it.
- Build and test with `scripts/verify.sh [module ...]`: it prints only the
  failures. Send any other long output to a file, then search it.
- For questions that need several whole files, long logs or web pages, ask the
  `reader` agent.
- Read code that removes or protects files yourself (`CleanKit`, the scheduled
  cleanup, moving folders to the Trash). A summary is not enough there.
- One session per issue.

## Compact instructions

Keep: the issue number and branch, decisions and why, files changed, checks run
with their results, and what is still to do. Drop file contents and logs that
can be read again.
