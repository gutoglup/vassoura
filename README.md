<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Vassoura app icon">
</p>

<h1 align="center">Vassoura</h1>

<p align="center">
  <b>Get your Mac's disk space back, and know what you're removing before it goes.</b><br>
  A native macOS cleaner made for developers and self-hosted CI machines.
</p>

<p align="center">
  <a href="https://github.com/gutoglup/vassoura/actions/workflows/ci.yml"><img src="https://github.com/gutoglup/vassoura/actions/workflows/ci.yml/badge.svg?branch=main&event=schedule" alt="CI status"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?logo=apple" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE.md"><img src="https://img.shields.io/badge/license-PolyForm%20Strict-blue" alt="PolyForm Strict license"></a>
</p>

<p align="center">
  <a href="#get-vassoura"><b>Get Vassoura</b></a> ·
  <a href="#what-it-finds">What it finds</a> ·
  <a href="#you-stay-in-control">Is it safe?</a> ·
  <a href="#questions">Questions</a>
</p>

![The Sweep screen: two old node_modules folders marked "Can sweep" and a CI work folder marked "Review"](docs/images/sweep.png)

Xcode build output, simulators, package caches and forgotten `node_modules`
pile up quietly. Vassoura (Portuguese for **broom**) shows where the space went,
explains each folder in plain words and lets you sweep what you choose.

- **See it all in one list.** Size, owner app, last use and a status for each
  folder: *Can sweep*, *Review* or *Protected*.
- **Judged by real use.** A project's `node_modules` is measured by when you
  last worked on the project, not by the folder's own dates. Build folders
  inside projects are judged the same way, a recent build counting as use.
- **Friendly to CI.** Shows what a GitHub Actions runner takes up, and cleans
  nothing while a job runs.
- **Native and private.** SwiftUI, a menu bar item, English, Brazilian
  Portuguese, Spanish, French, German and Japanese, and no analytics or telemetry.

## Get Vassoura

**[Download the latest release](https://github.com/gutoglup/vassoura/releases/latest)**
(macOS 26 or later). Unzip it and move Vassoura to the Applications folder. It
is signed and notarized by Apple.

The direct download can update itself. Once you agree, it checks for new versions
and shows what changed; it installs one only when you click. You can check at any
time with **Vassoura → Check for Updates…**. Versions 1.1.0 and earlier cannot update
themselves: download this release once, by hand. To be told about new releases
without the app, click **Watch → Custom → Releases** at the top of this page.

A sandboxed Mac App Store edition is on its way
([how the two differ](docs/distribution.md)).

## What it finds

| | Examples |
| --- | --- |
| **Xcode** | DerivedData, also inside projects, device support files, archives |
| **Swift** | A package's `.build` folder |
| **Rust** | A Cargo `target` folder, for projects with a `Cargo.lock` |
| **CocoaPods** | A `Pods` folder, for projects whose `Manifest.lock` matches the `Podfile.lock` |
| **Python** | A `.venv` or `venv` folder, for projects with a lockfile (uv, Poetry, Pipenv or PDM) |
| **Next.js** | A `.next` folder, for projects whose `package.json` names `next` |
| **Simulators** | Caches, devices, old runtimes |
| **JavaScript** | Old `node_modules`; npm, pnpm and Yarn caches |
| **Other tools** | Homebrew, CocoaPods, Gradle, Kotlin/Native, Android virtual devices, Docker data, VS Code extension installers |
| **Languages** | Cargo, Go modules and build cache, pip, uv, Bundler and RubyGems index; Maven for review |
| **Editors** | VS Code caches, for review |
| **AI models** | Ollama, Hugging Face and LM Studio models, always for review |
| **CI** | Self-hosted runner workspaces and logs |

Rules are plain JSON files. Missing one?
[Suggest it](https://github.com/gutoglup/vassoura/issues/new?template=new_rule.yml).

Also included: **history** (what grew between two scans, with a report to
export), **low space alerts** and an optional **scheduled cleanup**.

## You stay in control

- **You review before anything goes.** The one exception is the scheduled
  cleanup, which is off until you turn it on and is limited to Xcode build
  output, package downloads and runner logs.
- **Your files are off limits.** Documents, photos, mail, keychains and iCloud
  are *Protected* and never offered.
- **Any other folder, if you say so.** In the folder list you can move a folder
  to the Trash after confirming it, never delete it for good. Protected folders,
  your data and folders in use are refused, and you are warned when the folder
  has to do with a git repository.
- **Simulate first.** See how much you'd get back without removing anything.
- **You pick how.** Move to Trash, run the tool's own cleanup command, or delete
  permanently with a clear warning.
- **Everything is recorded,** and the code is here for you to read.

## Questions

**Is it free?** The source is free for noncommercial use under the
[license](#license). It is source-available, not open source.

**Does anything leave my Mac?** Not unless you set up an AI provider that is
outside it. Then only folder metadata is sent, never file contents. See the
[privacy policy](PRIVACY.md).

**Why does it ask for Full Disk Access?** To measure the whole disk. Without it
the app works in a limited mode and tells you which folders it skipped. The App
Store edition asks you to pick folders instead.

**Do I need AI?** No. It only explains folders that no rule recognizes, and it
never selects or removes anything.

**Does it find duplicate files?** No, and it is not planned. On an APFS disk a
copy made in Finder is usually a clone that takes almost no space, so removing
it frees little. Deciding which copy to keep is also hard to do safely. The
investigation is in [docs/duplicate-files.md](docs/duplicate-files.md). The
space that would come back was measured only on test files, not on real Macs,
and people's choice of copy was not measured, so the rule for building it (5 GB
back on most Macs, and people knowing which copy to keep) was not met.

## For developers

<details>
<summary><b>Build from source</b></summary>

Requires macOS 26 Tahoe or later and Xcode 26 or later.

```sh
git clone https://github.com/gutoglup/vassoura.git
cd vassoura
./scripts/bootstrap.sh            # enables the secret-scanning git hook
open Vassoura.xcworkspace         # then Run the "Vassoura" scheme
```

Run the tests from the command line:

```sh
swift test --package-path Packages
```

The app is signed to run locally by default. To sign with your own Apple
Developer team, copy `Config/Secrets.example.xcconfig` to
`Config/Secrets.xcconfig` (git-ignored) and fill in your team ID.

Vassoura asks for **Full Disk Access** to measure the whole disk. Without
it, the app runs in a limited mode and tells you which folders it skipped.

</details>

<details>
<summary><b>How the optional AI works, with eval results</b></summary>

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

</details>

<details>
<summary><b>Command line and MCP server</b></summary>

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

</details>

<details>
<summary><b>Project layout</b></summary>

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

</details>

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
