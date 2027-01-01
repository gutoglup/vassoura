#!/usr/bin/env bash
# Counts the lines a person has to review in this branch, and says when they are too many.
#   scripts/pr-size.sh [<base>]   <base> is the branch the pull request goes into; default origin/main
# In a stack, give the branch below. Translations, documents and files written by Xcode don't count.
# Never fails because of the size: a large change can be right, and the pull request says why.
set -euo pipefail

target=200
limit=400
base="${1:-origin/main}"
cd "$(dirname "$0")/.."

lines="$(git diff --numstat --no-renames "$base"...HEAD -- . \
  ':!*.xcstrings' ':!*.md' ':!*Package.resolved' ':!*.pbxproj' ':!*.xcscheme' |
  awk '
    $1 == "-" { next }            # an image or another binary file
    $1 == 0 { next }              # only removes: quick to read
    $3 ~ /Tests\// { tests += $1 + $2; files++; next }
    { code += $1 + $2; files++ }
    END { printf "%d %d %d", code, tests, files }')"
read -r code tests files <<< "$lines"
total=$((code + tests))

echo "To review: $total lines in $files files ($code of code, $tests of tests). Aim for $target, at most $limit."
if [ "$total" -gt "$limit" ]; then
  text="$total lines to review, over the limit of $limit. Split it into a stack, or say in the description why it can't be split. See docs/workflow.md."
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::warning title=Large pull request::$text"
  else
    echo "$text"
  fi
fi
