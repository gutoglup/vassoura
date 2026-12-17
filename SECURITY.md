# Security

## Reporting a vulnerability

Please report security problems privately through
[GitHub's private vulnerability reporting](https://github.com/gutoglup/vassoura/security/advisories/new)
instead of opening a public issue.

## Secrets policy

This repository is public, so anything committed is public forever, even
after the commit is removed.

- Vassoura needs **no secrets** to build or run. There is no project-wide AI
  key: each person's key lives in their own macOS Keychain.
- Never commit keys, tokens, certificates (`.p12`, `.p8`, `.cer`),
  provisioning profiles, `.env` files or `Config/Secrets.xcconfig`. They are
  git-ignored; use `.env.example` and `Config/Secrets.example.xcconfig` as
  templates with empty values.
- Secrets are checked in three places: the gitleaks pre-commit hook
  (`./scripts/bootstrap.sh`), the gitleaks check on every pull request and
  push, and a weekly scan of the whole history.
- Signing and notarization credentials, once needed, live only in GitHub
  Actions secrets, used only by the release workflow and never exposed to
  pull requests from forks.
- AI keys must never appear in logs, exported reports or error messages.

## If a secret leaks

1. Revoke and rotate the secret first. Deleting the commit is not enough.
2. Then remove it from history (`git filter-repo`) and force-push.
3. Note what happened in the pull request or issue that fixes it.
