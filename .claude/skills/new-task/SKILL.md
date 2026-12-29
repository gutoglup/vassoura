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

## 2. Branch
- `git fetch origin`, then `scripts/clean-worktrees.sh`: it removes the worktrees of closed issues, and keeps any with unsaved work.
- Work in a new worktree, `vassoura-worktrees/issue-$ARGUMENTS`, in the folder where `git worktree list` shows the others, on a branch `<type>/issue-$ARGUMENTS-<slug>` from `origin/main`. If the session already started in a worktree for this issue, use that one.
- In a fresh clone run `./scripts/bootstrap.sh`, so the secret hook is on. Never skip the hook.

## 3. Implement
- Give the `reader` agent what is long and only needs an answer: several whole files, logs, web pages. Do the design, the edits and anything that removes files yourself.
- Add tests (TestStore for features). Add new test targets to the `Vassoura` scheme, or CI will not run them.
- While working, run only the modules you changed: `scripts/verify.sh CleanKit AppFeature`.

## 4. Verify
- Run `scripts/verify.sh` once the work is complete, as a background command. It runs what CI runs and prints only the failures; open its logs only by searching them.
- For UI changes, run the app and look at it, in light and dark mode.
- Use a temporary sample folder. Do not scan the real home folder without asking.
- If `~/Library/Application Support/Vassoura` already exists, leave it alone. Remove only test data you created.
- Do not change system settings or grant permissions; ask the person to.

## 5. Publish
- Once step 4 passes and the work is committed, push the branch and open the PR without asking, using `.github/pull_request_template.md`. If a check fails, do not open it: say what failed.
- If the branch depends on one that is not merged, set that branch as the PR base and say which one to merge first.
- **Never push to `main`, and never merge unless asked.**
- Use `Closes #$ARGUMENTS` only if the whole issue is done, otherwise `Part of #$ARGUMENTS`.
- Run the `pr-report` agent with the PR number only when the person asks for the report. It publishes lint, tests and snapshots as a PR artifact (public, like the repository). Say what it published. A failed report does not hold the PR.
- Its snapshots cover only the Folders view (`scripts/pr-report/`). If the PR needs other screenshots, say where the files are and that they must be attached before merging.

## 6. CI
- Watch the run with one background command (`gh run watch <id> --exit-status > /dev/null`). Don't poll with `sleep`: each check rereads the whole session.
- `The job was not acquired by Runner` means no macOS runner was available: nothing was tested. Do not call it a code failure. The `Rerun CI` workflow reruns it, up to 8 attempts; only after those, rerun it yourself (`gh run rerun <id> --failed`).
- Any other failure: send `gh run view <id> --log-failed` to a file, search it, fix the cause, run step 4 again and push. After two failed fixes, stop and explain.

## 7. Finish
- Report last, in a few lines: what was done, what was checked, what was not, the limits, and the PR link.
- Don't check or wait for the merge: a separate agent follows merged pull requests and their issues.
- Tell the person to `/clear` before the next issue.
