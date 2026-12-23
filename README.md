# Vassoura

A native macOS app that shows what is taking up space on your disk and
suggests what is safe to remove: caches, build folders, simulators,
`node_modules` you haven't touched in months, CI runner leftovers and more.

*Vassoura* is Portuguese for **broom**: it sweeps up what's left over.

> **Status:** early development (phase 0, foundation). There is no release
> to download yet.
> Vassoura will be distributed on the Mac App Store
> ([what that changes](docs/distribution.md)).

## What it will do

- **One list, not a mosaic.** Every folder in a fast, plain list with its
  size, owner app, real last use and a status: *Can sweep*, *Review* or
  *Protected*.
- **Real last use.** A project's `node_modules` is judged by when you last
  worked on the project, not by the folder's own dates.
- **Developer and CI folders recognized.** DerivedData, simulators, Gradle,
  Kotlin/Native, CocoaPods, Homebrew and self-hosted runner workspaces are
  covered by rules.
- **Safe by default.** Everything goes to the Trash, protected folders are
  never offered, and every cleanup is recorded.
- **Your AI, not ours.** AI is optional and only explains folders no rule
  recognizes. You choose the provider: Apple's on-device model, a local
  server (Ollama, LM Studio) or your own API key. Vassoura has no server and
  no key of its own. Only folder metadata is sent, never file contents, and
  keys stay in your Keychain.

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

Run the package tests from the command line:

```sh
swift test --package-path Packages
```

The app is signed to run locally by default. To sign with your own Apple
Developer team, copy `Config/Secrets.example.xcconfig` to
`Config/Secrets.xcconfig` (git-ignored) and fill in your team ID.

Vassoura asks for **Full Disk Access** to measure the whole disk. Without
it, the app runs in a limited mode and tells you which folders it skipped.

## Project layout

```
App/                  macOS app: entry point only
Config/               xcconfig files (Secrets.xcconfig is local and ignored)
Packages/             one Swift package, independent modules
  Sources/
    AppFeature/       root reducer and window (TCA)
    DesignSystem/     colors, typography, list rows, status badges
    DiskAccessKit/    Full Disk Access check and limited mode
    ScanKit/          disk scan and index            (phase 1)
    RulesKit/         rules for known folders        (phase 1)
    CleanKit/         Trash, official commands, history (phase 1)
    ClassifierKit/    your AI provider, folder cards (phase 2)
    SecretsKit/       Keychain storage for your keys (phase 2)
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
