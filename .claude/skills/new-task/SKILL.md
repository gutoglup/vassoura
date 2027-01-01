---
name: new-task
description: Take a Vassoura GitHub issue from reading it to an open pull request. Use as /new-task <issue number>.
argument-hint: <issue number>
disable-model-invocation: true
---

# New task: issue #$ARGUMENTS

Reply to the person in Portuguese. `CLAUDE.md` and `CONTRIBUTING.md` hold the rules for code, tests, text and commits; this is only the order of work.

## 0. Before starting
- No issue number above: ask for it and stop.
- This conversation already worked on another issue: stop, and ask the person to `/clear` or open a new session and run `/new-task $ARGUMENTS` there. Old context is reread on every request; it is the largest cost of this workflow. Go on here only if they insist.

## 1. Understand
- Read the issue with its comments: `gh issue view $ARGUMENTS --json title,state,body,comments --jq '.title, .state, .body, (.comments[] | "\(.author.login): \(.body)")'`. Then the issues it depends on.
- Assign it to who asked for the task: `gh issue edit $ARGUMENTS --add-assignee @me` (their login instead, if it isn't the account `gh` uses).
- List open PRs with only what you need: `gh pr list --json number,title,headRefName`. Always give `gh` `--json` and `--jq`, and read a PR's diff one file at a time.
- If a dependency is not merged, say what can be delivered without it and go on with that. Ask only if nothing can.

- Plan the parts before writing code. Each does one thing with its tests, and has at most 400 lines to review; aim for 200. Say the plan in a few lines: what each part holds, and which needs which. Read "Size" and "Stacks" in `docs/workflow.md` when there is more than one.
- Do at most 4 parts now. If the issue needs more, the rest is for a later task.

## 2. Branch
- `git fetch origin`, then `scripts/clean-worktrees.sh`: it removes the worktrees of closed issues, and keeps any with unsaved work.
- Work in a new worktree, `vassoura-worktrees/issue-$ARGUMENTS`, in the folder where `git worktree list` shows the others, on a branch `<type>/issue-$ARGUMENTS-<slug>` from `origin/main`. If the session already started in a worktree for this issue, use that one.
- In a fresh clone run `./scripts/bootstrap.sh`, so the secret hook is on. Never skip the hook.

## 3. Implement
- Give the `reader` agent what is long and only needs an answer: several whole files, logs, web pages. Do the design, the edits and anything that removes files yourself.
- Add tests (TestStore for features). Add new test targets to the `Vassoura` scheme, or CI will not run them.
- While working, run only the modules you changed: `scripts/verify.sh CleanKit AppFeature`.

- Finish a part, commit it, then start the next: `git switch -c <next branch>` if it needs this one, or from `origin/main` if it doesn't.
- Run `scripts/pr-size.sh <branch below>` before each commit that ends a part. Over 400: split it now, while it is easy.

## 4. Verify
- In a stack, run step 4 on each part, from the bottom: each one must pass alone.
- Run `scripts/verify.sh` once the work is complete, as a background command. It runs what CI runs and prints only the failures; open its logs only by searching them.
- For UI changes, run the app and look at it, in light and dark mode.
- Use a temporary sample folder. Do not scan the real home folder without asking.
- If `~/Library/Application Support/Vassoura` already exists, leave it alone. Remove only test data you created.
- Do not change system settings or grant permissions; ask the person to.

## 5. Publish
- Once step 4 passes and the work is committed, push the branch and open the PR without asking, using `.github/pull_request_template.md`. If a check fails, do not open it: say what failed.
- List each new text in English and Portuguese in the PR: translations are collapsed in the diff.
- Open one PR for each part. A part that needs another goes on its branch (`gh pr create --base <branch below>`). Then join them, from the bottom: `gh stack link <PR> <PR> <PR>`. `gh stack` missing means `gh extension install github/gh-stack`.
- To fix a lower part, commit on its branch, then `gh stack init <branches, from the bottom>` if this worktree doesn't follow the stack yet, `gh stack rebase --upstack` and `gh stack push`.
- **Never push to `main`, and never merge unless asked.**
- Use `Closes #$ARGUMENTS` only if the whole issue is done, in a stack only in the top PR. Otherwise `Part of #$ARGUMENTS`, and never "close", "fix" or "resolve" before the number, not even in "does not close": GitHub closes the issue anyway.

## 6. Snapshots
If the PR changes what a screen shows, publish snapshots of it as an artifact, in the PR's Artifacts tab. Do it right after opening the PR, without waiting for CI and without asking. They are public, like the repository. A PR that changes no screen gets no artifact. Lint and test results don't go there: CI shows them.
- Write the scenes in `/tmp/pr-scenes-$ARGUMENTS.swift`, with `scripts/pr-report/FoldersSnapshots.swift` as the model: a suite `PRSnapshotTests` that calls `PRSnapshot.draw` once for each state the PR adds or changes. Made-up data only. Don't commit it. A change only in the Folders view that the model already shows needs no file.
- Run the `pr-report` agent with the PR number, the scenes file and what each scene shows. It runs `scripts/pr-report.sh`, looks at the images and publishes.
- If the scenes don't build or draw, fix them and run it again. After two failed fixes, stop and say which screens have no snapshot.
- A later push that changes those screens makes the snapshots old: run it again, and it replaces them.
- Snapshots don't show the toolbar, menus or animations. Say so if the PR changes them.
- Snapshots that can't be published don't hold the PR. Say why: `gh pr-artifact` missing means `gh extension install github/gh-pr-artifact`.

## 7. CI
- Watch the run with one background command (`gh run watch <id> --exit-status > /dev/null`). Don't poll with `sleep`: each check rereads the whole session.
- `The job was not acquired by Runner` means no macOS runner was available: nothing was tested. Do not call it a code failure. The `Rerun CI` workflow reruns it, up to 8 attempts; only after those, rerun it yourself (`gh run rerun <id> --failed`).
- Any other failure: send `gh run view <id> --log-failed` to a file, search it, fix the cause, run step 4 again and push. After two failed fixes, stop and explain.

## 8. Finish
- Report last, in a few lines: what was done, what was checked, what was not, the limits, and the links to the PR and its snapshots.
- Don't check or wait for the merge: a separate agent follows merged pull requests and their issues.
- Tell the person to `/clear` before the next issue.
