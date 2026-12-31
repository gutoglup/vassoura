# How a change gets to `main`

From an issue to the merge: who does what, how a large change is split, and what is checked on the way.

## The whole path

```mermaid
flowchart TD
    issue["Issue"] --> orchestrator["Orchestrator (Lidia)<br/>runs every 2 hours, picks what is ready"]
    issue --> person["A person runs /new-task"]
    orchestrator --> plan
    person --> plan["Plan the parts<br/>before writing code"]
    plan --> size{"More than 400<br/>lines to review?"}
    size -- no --> one["One pull request"]
    size -- yes --> stack["A stack of 2 to 4<br/>pull requests"]
    one --> verify["scripts/verify.sh<br/>scripts/pr-size.sh"]
    stack --> verify
    verify --> open["Open the pull request"]
    open --> snapshots["Snapshots, if a screen changes"]
    open --> ci["CI: Lint, Build and test, Gitleaks"]
    snapshots --> review["Augusto reviews and merges"]
    ci --> review
    review --> left{"Anything left<br/>in the issue?"}
    left -- yes --> plan
    left -- no --> done["Issue closed"]
```

| Who | Does | Never does |
| --- | --- | --- |
| Orchestrator | Picks issues, starts workers, checks if a merged pull request was only a part | Merges, closes or reopens issues |
| Worker | Plans, writes, tests, opens the pull requests and their snapshots | Merges, pushes to `main` |
| CI | Checks every pull request, also each one in a stack | |
| Augusto | Reviews, decides, merges | |

## Size

**One pull request does one thing, with its tests.** Aim for 200 lines of code and tests; 400 is the limit.

- `scripts/pr-size.sh` counts them. CI shows a warning above the limit, and does not block the merge.
- Translations, documents, files that only lose lines, and files Xcode writes don't count.
- Above the limit: split it, or say in the description why it can't be split. A rename across the app is a fair reason. "It was all one feature" is not.
- A bug fix, a refactoring and a new feature go in separate pull requests, even when small.

Translations are collapsed in the diff, because they were 60% of the lines of the last 60 pull requests (measured on 2026-12-31). So that nobody misses a bad text, the description lists each new one in English and Portuguese.

## Stacks

When a part needs one that is not merged yet, its pull request goes on top of the other. Each one shows only its own changes.

```mermaid
flowchart BT
    main[("main")]
    pr1["<b>PR 1: base</b><br/>types and logic in a kit, with tests"] --> main
    pr2["<b>PR 2: feature</b><br/>reducer, with tests"] --> pr1
    pr3["<b>PR 3: screen</b><br/>view, texts, snapshots"] --> pr2
```

- **Split by layer,** as above, or **by behavior:** first keep a folder, then undo it, then the list in Settings.
- **Each part works alone.** After it is merged, `main` builds, the tests pass and nobody sees half a feature.
- **At most 4 in a stack.** Each one is a run on a macOS machine, and they are scarce. Parts that don't need each other are not a stack: open them from `main`.
- **Merge from the bottom up.** GitHub then moves the next one to `main`. Merging one in the middle merges those below it too.

```mermaid
sequenceDiagram
    participant W as Worker
    participant G as GitHub
    participant A as Augusto
    W->>G: Opens PR 1, PR 2 on PR 1, PR 3 on PR 2
    W->>G: gh stack link 1 2 3
    G->>G: CI on each one
    A->>G: Asks for a change in PR 1
    W->>G: Fixes PR 1, gh stack rebase --upstack, gh stack push
    A->>G: Merges PR 1
    G->>G: PR 2 now goes into main
    A->>G: Merges PR 2, then PR 3
```

### Commands

They need `gh extension install github/gh-stack`, once.

| To | Run |
| --- | --- |
| Start the next part on top of this one | `git switch -c <next branch>` |
| Count the lines of a part | `scripts/pr-size.sh <branch below>` |
| Open a part | `gh pr create --base <branch below>` |
| Join the pull requests in a stack | `gh stack link <bottom> <next> <top>` |
| Follow the stack on this Mac | `gh stack init <bottom> <next> <top>` (branches) |
| Pass a fix in a lower part up | `gh stack rebase --upstack`, then `gh stack push` |
| Catch up after a merge | `gh stack sync` |

More in [GitHub's documentation](https://docs.github.com/en/pull-requests/get-started/about-stacked-prs).

## Checks

| When | What | Blocks the merge |
| --- | --- | --- |
| Before the pull request | `scripts/verify.sh`: lint, tests, translations | A worker doesn't open it |
| On the pull request | Lint, Build and test, Gitleaks | Yes |
| On the pull request | Size | No, only a warning |
| Right after it is opened | Snapshots, if a screen changes | No |
| Once a day | `main` is built and tested | Opens an issue if it fails |

## Where each rule lives

| Rule | File |
| --- | --- |
| Steps of a task | `.claude/skills/new-task/SKILL.md` |
| Code, text and commits | `CONTRIBUTING.md` |
| Size | `scripts/pr-size.sh` |
| Collapsed files | `.gitattributes` |
| Checks | `.github/workflows/ci.yml` |

The size and the idea of a stack follow [Google's guide on small changes](https://google.github.io/eng-practices/review/developer/small-cls.html).
