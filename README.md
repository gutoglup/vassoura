<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Vassoura app icon">
</p>

# Vassoura

![The Sweep screen: two old node_modules folders marked "Can sweep" and a CI work folder marked "Review"](docs/images/sweep.png)

A native macOS app that shows what is taking up space on your disk and
suggests what is safe to remove: caches, build folders, simulators,
`node_modules` you haven't touched in months, CI runner leftovers and more.

*Vassoura* is Portuguese for **broom**: it sweeps up what's left over.

> **Status:** early development. The scan, the cleanup, the AI providers and
> the menu bar item work; there is no release to download yet, so
> [build it from source](#build-from-source). Vassoura will be distributed on
> the Mac App Store ([what that changes](docs/distribution.md)).

## How the AI works

- **One interface, three kinds of provider:** Claude API, any OpenAI-compatible server (Ollama, LM Studio) and Apple's on-device model.
- **Structured outputs:** answers must match a JSON schema. Refusals and cut-off answers are treated as "no answer", never guessed.
- **Evals:** 24 labelled folders to work with, plus 20 held out to check prompt changes.
- **Cost control:** cached answers and a request limit per scan.
- **Privacy:** only folder metadata is sent, never file contents. Every request is logged and shown to you.

AI is optional and only explains folders that no rule recognizes. It never
selects or removes anything. Vassoura has no server and no key of its own, and
your keys stay in your Keychain.

### Results

How often the answer matches the one a person gave. No answer counts as wrong.

| Provider | Set | Owner | Kind |
| --- | --- | --- | --- |
| Apple on-device (macOS 26.6.1) | labelled (24) | 14–15/24 (58–63%) | 17–18/24 (71–75%) |
| Apple on-device (macOS 26.6.1) | held out (20) | 12/20 (60%) | 10/20 (50%) |

Measured twice, on 2026-12-24: the model does not always answer the same. The
folders are made up and the sets are small, so read this as a rough guide. Claude and OpenAI-compatible servers have
not been measured yet. To run Apple's model on your Mac:

```sh
VASSOURA_MODEL_TESTS=1 swift test --package-path Packages --filter RealAppleModel
```

## What it does

- **One list, not a mosaic.** Every folder in a plain list with its size, owner
  app, last use and a status: *Can sweep*, *Review* or *Protected*.
- **Real last use.** A project's `node_modules` is judged by when you last
  worked on the project, not by the folder's own dates.
- **Developer and CI folders recognized.** DerivedData, simulators, Gradle,
  Kotlin/Native, CocoaPods, Homebrew and self-hosted runner workspaces are
  covered by rules.
- **Safe by default.** Nothing is removed without your review, protected
  folders are never offered, and every cleanup is recorded.
- **History.** What grew and what shrank between two scans, and a report to
  export.
- **Menu bar.** Free space at a glance, and a notification when it runs low.
- **Self-hosted runner.** What a GitHub Actions runner takes up, and its jobs
  per repository. Nothing is cleaned while a job runs.

## Requirements

- macOS 26 Tahoe or later
- Xcode 26 or later (to build)

## Build from source

```sh
git clone https://github.com/gutoglup/vassoura.git
cd vassoura
./scripts/bootstrap.sh            # enables the secret-scanning git hook
open Vassoura.xcworkspace         # then Run the "Vassoura" scheme
```

The project has 213 tests. Run them from the command line:

```sh
swift test --package-path Packages
```

The app is signed to run locally by default. To sign with your own Apple
Developer team, copy `Config/Secrets.example.xcconfig` to
`Config/Secrets.xcconfig` (git-ignored) and fill in your team ID.

Vassoura asks for **Full Disk Access** to measure the whole disk. Without
it, the app runs in a limited mode and tells you which folders it skipped.

## Command line and MCP server

The same scan, rules and cleanup are available as `vassoura`. The app doesn't
install it: build it from source.

```sh
swift build -c release --package-path Packages --product vassoura
cd Packages/.build/release        # keep the binary next to its .bundle folders
./vassoura scan ~/Library/Developer
./vassoura clean ~/Library/Developer/Xcode/DerivedData
```

`clean` shows what it would remove and waits for you to type `yes`. Folders go
to the Trash, and the cleanup shows up in the app's history.

`vassoura mcp` is a [Model Context Protocol](https://modelcontextprotocol.io)
server with two read-only tools, `scan_folder` and `explain_folder`; it has no
tool that removes anything. It reads your home folder unless you pass
`--root <folder>`. **The folder names it returns go to whatever model your
client uses.** For Claude Code:

```sh
claude mcp add vassoura -- /path/to/vassoura mcp --root ~/Library/Developer
```

## Project layout

```
App/                  macOS app: entry point only
Config/               xcconfig files (Secrets.xcconfig is local and ignored)
Packages/             one Swift package, independent modules
  Sources/
    AppFeature/       root reducer and window (TCA)
    DesignSystem/     colors, typography, list rows, status badges
    DiskAccessKit/    Full Disk Access check and limited mode
    ScanKit/          disk scan, index and scan history
    RulesKit/         rules for known folders
    CleanKit/         Trash, official commands, cleanup history
    CommandKit/       command line and MCP server
    VassouraCLI/      the `vassoura` executable
    ClassifierKit/    your AI provider, folder cards
    SecretsKit/       Keychain storage for your keys
    AlertKit/         low free space notification
    RunnerKit/        self-hosted GitHub Actions runner
  Tests/
.github/workflows/    CI and secret scanning
```

Features depend on kits; kits never depend on features or SwiftUI. State
lives in [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).

## Secrets

This repository is public. No key, token or certificate may ever be
committed, not even briefly. See [SECURITY.md](SECURITY.md) for the rules
and for how to report a vulnerability.

## Contributing

Issues and ideas are welcome. Code contributions require a Contributor
License Agreement; see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Copyright © 2026 Augusto César Nascimento dos Reis.

Vassoura is source-available under the
[PolyForm Strict License 1.0.0](LICENSE.md): you may use it for
noncommercial purposes, but you may not distribute it or make changes or new
works based on it. Publishing builds of Vassoura, on the App Store or
anywhere else, is reserved to the author.
