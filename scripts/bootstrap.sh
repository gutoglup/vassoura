#!/bin/sh
# One-time setup for a fresh clone. Safe to run again.
set -eu

cd "$(git rev-parse --show-toplevel)"

git config core.hooksPath .githooks
echo "Git hooks enabled (.githooks)."

missing=""
for tool in gitleaks swiftlint; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    missing="$missing $tool"
  fi
done

if [ -n "$missing" ]; then
  echo "Missing tools:$missing"
  echo "Install them with: brew install$missing"
else
  echo "All tools found."
fi

if [ ! -f Config/Secrets.xcconfig ]; then
  echo "Optional: copy Config/Secrets.example.xcconfig to Config/Secrets.xcconfig to sign with your team."
fi
