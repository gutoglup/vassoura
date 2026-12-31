# Distribution: two editions

Decided on 2026-12-25, replacing the decision of 2026-12-23 to ship only on the
Mac App Store ([issue #22](https://github.com/gutoglup/vassoura/issues/22)).
One code base, two builds:

| | Direct download | Mac App Store |
| --- | --- | --- |
| Signing | Developer ID, notarized | App Store |
| App Sandbox | Off | On |
| Access | Full Disk Access | The folders the person picks (#81) |
| Official commands | Run by the app | Move to Trash, or a command to copy (#62) |
| Scheduled cleanup | As today | The same agent; moves to the Trash, and Put Back works for it |
| Runner hooks | Created by the app | A command to copy and run in Terminal |
| Updates | By hand, for now | The App Store |

The direct download keeps what the app does today. The sections below are about
the App Store edition, which does not exist yet: the app must not get the sandbox
before the changes below, or it can't scan.

Each build has its own icon, and Settings names the edition:

| Build | Icon | How it is chosen |
| --- | --- | --- |
| Mac App Store | `AppIcon`, teal | The Release default |
| Direct download | `AppIconDirect`, violet | Build Release with `ASSETCATALOG_COMPILER_APPICON_NAME=AppIconDirect` |
| Development | `AppIconDev`, the broom on a blueprint | `Config/Debug.xcconfig` |

Publishing either one needs the paid Apple Developer Program.

## Releasing

Both editions are released with [fastlane](https://fastlane.tools)
(`brew install fastlane`). Copy `fastlane/.env.example` to `fastlane/.env` and
fill it in. The version is `MARKETING_VERSION` in `Config/App.xcconfig`, and a
release is only made from a clean checkout of `origin/main`.

| Command | What it does | Needs |
| --- | --- | --- |
| `fastlane direct` | Signs, notarizes and attaches the app to a **draft** GitHub release | Developer ID certificate, API key, `gh` signed in |
| `fastlane direct build_only:true` | Builds and signs the direct download only | Developer ID certificate, `TEAM_ID` |
| `fastlane appstore` | Uploads a sandboxed build to TestFlight | API key, App Store Connect app record |

Publishing the draft and submitting for review are done by hand.

### Updates of the direct download

- The release lane signs an `appcast.xml` with Sparkle's `generate_appcast`, using the EdDSA
  key in the Keychain of the person who releases (`generate_keys -p` must match the key in the app),
  and attaches it to the draft. The app reads `releases/latest/download/appcast.xml`, so the
  appcast goes live only when the draft is published as the latest release.
- The private key is never in the repository, and is backed up by its owner. Losing it means
  the next releases cannot reach existing installs.
- The build number (`CURRENT_PROJECT_VERSION`) must rise on every release: Sparkle compares it.
- Versions 1.1.0 and earlier have no updater: their users download the release by hand once.

## What the sandbox changes

Measured on 2026-12-23 with a small ad-hoc signed app, sandboxed with
`files.user-selected.read-write` and `files.bookmarks.app-scope`, running the
same checks with and without the sandbox. It was not Vassoura, and nothing went
through App Review.

| Check | Result in the sandbox | What to do |
| --- | --- | --- |
| Home folder given by the system | The app's container | Use the folder the person picks (`RulesKit`, `CleanKit`, `AppFeature`) |
| Folders not picked | Denied | Ask with a folder picker (`DiskAccessKit`, `AppFeature`) |
| Picked folder, also after a new launch | Readable, through a security-scoped bookmark | Keep the bookmark |
| Move to Trash inside the picked folder | Works | Nothing |
| `brew`, `npm` from nvm | Could not be launched | Move to Trash, or a command to copy (#62) |
| `xcrun simctl` | Refused: "cannot be used within an App Sandbox" | Same |
| `pgrep` | Fails: "Cannot get process list" | Use `sysctl` (#61) |
| `NSRunningApplication` | Works | Nothing |
| `git` as the app runs it, from Xcode or the Command Line Tools | Works | Check again in the real app (`RulesKit/NodeProjects/Git.swift`) |
| `/usr/bin/git` | Refused | Already avoided |

**Cleaning would be blocked by mistake.** `RunningApps` takes any answer from
`pgrep` other than "nothing matched" as "running", so folders guarded by a
process name would always be refused. `sysctl` can list processes and their
command lines inside the sandbox, and replaces `pgrep` (#61). Whether App Review
accepts that is not known.

## The home folder and a background agent

Measured on 2026-12-25 with a small sandboxed app signed with Developer ID,
after picking the home folder. It was not Vassoura, and nothing went through App
Review.

- The bookmark gives access to Xcode, simulator, npm, Homebrew and Gradle data,
  also after a relaunch. Move to Trash works.
- `getpwuid` returns the real home folder, not the container.
- macOS still asks about Documents, Desktop and Downloads, and keeps Mail and
  the Trash closed.
- An `SMAppService` agent, registered and run at load, resolved the same
  bookmark and had the same access. A run at a scheduled hour, and after a
  restart, was not tried.

## Decided about official commands

The app will not run `brew`, `npm` or `simctl`, not even through a script the
person installs (`NSUserUnixTask`): the review risk is not worth it. It offers
Move to Trash where that is safe and a command to copy and run in Terminal (#62).

**`git` and the home folder.** `git` is given the person's home folder when the
app may read it, so their global ignore file and filters apply. Without access it
gets the container's: ignored files may then count as uncommitted changes, which
only means fewer suggestions.

Not tried: picking the whole home folder, `docker` (its daemon was not running),
a Homebrew `git`, and a build signed for the store. An Apple engineer
[wrote](https://developer.apple.com/forums/thread/807142) that guiding people to
grant Full Disk Access gets an app rejected.

## The home folder in the sandbox

Rules, protection, the scan, history and the AI folder cards use the person's
home folder, not the container the system answers with (#82). With folders picked
one by one, only those are scanned, every scan is a full one, and the simulator
runtimes outside the home folder are not read yet.

**Data of the direct download is not migrated.** The scan index and history in
`~/Library/Application Support/Vassoura` can be rebuilt by scanning, and no
version had been released when this was decided. The sandboxed edition starts
its own in the container.

## Scheduled cleanup and runner hooks

Decided for [#83](https://github.com/gutoglup/vassoura/issues/83).

- **Scheduled cleanup stays.** The agent is off until the person turns it on
  (guideline 2.4.5(iii)). It opens the saved folder access before reading
  anything, and does nothing when there is none. It can't run official commands,
  so everything it takes goes to the Trash.
- **Put Back works for scheduled cleanup in both builds.** Each item a night
  moves to the Trash is recorded with where it went, so History offers Put Back
  for it like any other item, and Put Back All for a whole night. Nothing in the
  sandbox changes that path: it needs the folder access the person already gave
  and the Trash entry, not a command. Not tried: Put Back of an item the agent
  moved while the app was not running, on a second volume.
- **The app writes no hook scripts.** Another program runs them (2.4.5(ii)), so
  the app shows a command that creates them, to copy and run in Terminal, as for
  official commands. Reading the job notes in `~/.vassoura` needs the home
  folder.
- **Runner detection works.** Measured on 2026-12-26 with a small ad-hoc signed,
  sandboxed app built from `CleanKit/ProcessList.swift`: `sysctl` returned the
  command lines of stand-in `Runner.Listener` and `Runner.Worker` processes of the
  same user. A runner installed as another user was not tried.

Not tried: an agent run at its scheduled hour or after a restart, and a runner
folder picked outside the granted folders, whose access is not kept after the app
quits.

## Issues to revisit

- #26, automatic updates: the App Store does them there. The direct download checks with Sparkle, after the person agrees (#221).
- #45, first run: an onboarding with the folder choices replaces the Full Disk Access guide (#81).
- #32, command line tool and MCP server: can't be installed by the app.
- #55, finding official commands: no longer applies once commands are gone.

## Order of work

1. Pick folders and keep access to them (#81), after a sandboxed prototype.
2. Replace the home folder lookups (#82).
3. Replace the process check (#61) and the official commands (#62).
4. Turn on the sandbox, then sign and submit (#84).
