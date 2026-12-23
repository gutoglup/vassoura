# Distribution: Mac App Store

Decided on 2026-12-23 ([issue #22](https://github.com/gutoglup/vassoura/issues/22)).
The other options were a notarized direct download and source only.

Publishing needs the paid Apple Developer Program. The app must run in the App
Sandbox. It does not yet: turning it on before the changes below would leave the
app unable to scan.

## What changes in the code

Expected from how the sandbox works; none of it has been tried yet.

| Today | In the sandbox | Where |
| --- | --- | --- |
| Reads the whole disk with Full Disk Access | Reads folders the person picks, kept with security-scoped bookmarks | `DiskAccessKit`, `AppFeature` |
| Takes the home folder from the system | The system answers with the app's container: use the picked folder | `RulesKit`, `CleanKit`, `AppFeature` |
| Runs official commands (`brew`, `simctl`, `npm`…) | Not available: offer Move to Trash, or show the command to copy | `CleanKit/OfficialCommand.swift` |
| Runs `git` to see whether a project has uncommitted changes | Needs another way to read the repository. Until then, do not suggest `node_modules` | `RulesKit/NodeProjects/Git.swift` |
| Runs `pgrep` and lists apps to block cleaning what is in use | Command line processes can't be checked: decide what to block | `CleanKit/RunningApps.swift` |
| Rules for folders outside the home folder | Only when the person picks them | `RulesKit/Resources/rules.json` |

Safety must not get weaker on the way: where a check can no longer be made, the
folder is not offered for sweeping.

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
3. Replace or drop what runs other programs.
4. Turn on the sandbox, then sign and submit.
