---
name: nova-task
description: Take a Vassoura GitHub issue from reading it to an open pull request. Use as /nova-task <issue number>.
argument-hint: <issue number>
disable-model-invocation: true
---

# New task: issue #$ARGUMENTS

Reply to the person in Portuguese. Code, comments, commits and pull requests are in English (see `CONTRIBUTING.md`).

## 1. Understand
- Read the issue (`gh issue view $ARGUMENTS`) and the issues it depends on.
- Check open PRs. If a dependency is not merged, say so and say what can and cannot be delivered without it before writing code.

## 2. Branch
- `git fetch origin`, then work in a separate worktree or temporary clone, on a new branch from `origin/main`.
- In a fresh clone run `./scripts/bootstrap.sh`, so the secret hook is on. Never skip the hook.

## 3. Implement
- Follow the module rule: features depend on kits; kits never depend on features or SwiftUI.
- Add tests (TestStore for features). Anything near cleanup code needs a "never deletes" test.
- Add new test targets to the `Vassoura` scheme, or CI will not run them.

## 4. Verify
```
swiftlint --strict
xcodebuild test -workspace Vassoura.xcworkspace -scheme Vassoura \
  -destination 'platform=macOS' -skipMacroValidation \
  -skipPackagePluginValidation CODE_SIGN_IDENTITY=-
```
- Send the `xcodebuild` output to a file and search it for the failures; don't print it all.
- For UI changes, run the app and look at it, in light and dark mode.
- Use a temporary sample folder. Do not scan the real home folder without asking.
- If `~/Library/Application Support/Vassoura` already exists, leave it alone. Remove only test data you created.
- Do not change system settings or grant permissions; ask the person to.

## 5. Publish
- Commit with Conventional Commits.
- Report what was done, what was checked, what was not, and the limits.
- Once the checks in step 4 pass and the work is committed, push the branch and open the PR without asking, using `.github/pull_request_template.md`. If a check fails, do not open it: say what failed.
- If the branch depends on one that is not merged, set that branch as the PR base and say which one to merge first.
- **Never push to `main`, and never merge unless asked.**
- Use `Closes #$ARGUMENTS` only if the whole issue is done, otherwise `Part of #$ARGUMENTS`.
- After opening the PR, run the `pr-report` agent with its number. It publishes lint, tests and snapshots as a PR artifact (public, like the repository). Say what it published. A failed report does not hold the PR.
- Its snapshots cover only the Folders view (`scripts/pr-report/`). If the PR needs other screenshots, say where the files are and that they must be attached before merging.

## 6. CI
- Watch the run with one background command (`gh run watch <id> --exit-status > /dev/null`). Don't poll with `sleep`: each check rereads the whole session.
- `The job was not acquired by Runner` means no macOS runner was available: nothing was tested. Do not call it a code failure. The `Rerun CI` workflow reruns it, up to 8 attempts; only after those, rerun it yourself (`gh run rerun <id> --failed`).
- CI uses the `xcode-27` runner with the Xcode version set in `.github/workflows/ci.yml`.

## 7. After the merge
- Nothing to do here: don't check or wait for the merge. A separate agent follows merged pull requests and their issues.
- Tell the person to `/clear` before the next issue.
