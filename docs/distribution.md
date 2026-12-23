# Distribution: Mac App Store

Decided on 2026-12-23 ([issue #22](https://github.com/gutoglup/vassoura/issues/22)).
The other options were a notarized direct download and source only.

Publishing needs the paid Apple Developer Program. The app must run in the App
Sandbox. It does not yet: turning it on before the changes below would leave the
app unable to scan.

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
| `brew`, `npm` from nvm | Could not be launched | Drop the official commands, or show them to copy (`CleanKit/OfficialCommand.swift`) |
| `xcrun simctl` | Refused: "cannot be used within an App Sandbox" | Same |
| `pgrep` | Fails: "Cannot get process list" | See below (`CleanKit/RunningApps.swift`) |
| `NSRunningApplication` | Works | Nothing |
| `git` as the app runs it, from Xcode or the Command Line Tools | Works | Check again in the real app (`RulesKit/NodeProjects/Git.swift`) |
| `/usr/bin/git` | Refused | Already avoided |

**Cleaning would be blocked by mistake.** `RunningApps` takes any answer from
`pgrep` other than "nothing matched" as "running". In the sandbox `pgrep` fails,
so folders guarded by a process name (Xcode build output, Gradle, CI runners)
would always be refused. It has to change before the sandbox is turned on,
without offering a folder that is in use.

**`git` reads less configuration.** With the container as its home it does not
see the person's global ignore file or filters. Ignored files may then count as
uncommitted changes, which only means fewer suggestions.

Not tried: picking the whole home folder, `docker` (its daemon was not running),
a Homebrew `git`, and a build signed for the store. An Apple engineer
[wrote](https://developer.apple.com/forums/thread/807142) that guiding people to
grant Full Disk Access gets an app rejected.

## Issues to revisit

- #26, automatic updates: the App Store does them.
- #45, first run: a folder picker replaces the Full Disk Access guide.
- #28 and #30, scheduled cleanup and runner hooks: a `launchd` agent and shell
  hooks have to be rethought.
- #32, command line tool and MCP server: can't be installed by the app.
- #55, finding official commands: no longer applies once commands are gone.

## Order of work

1. Pick folders and keep access to them.
2. Replace the home folder lookups.
3. Replace the process check and drop the official commands.
4. Turn on the sandbox, then sign and submit.
