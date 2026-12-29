#!/usr/bin/env bash
# Removes the worktrees of closed issues: those in a folder `vassoura-worktrees/issue-<number>`.
#   scripts/clean-worktrees.sh [--dry-run]
# Keeps one that has changes, ignored files other than build output, or a program working in it.
# The local branch always stays, so no commit is lost.
set -euo pipefail

dry=""
case "${1:-}" in
  "") ;;
  --dry-run) dry="yes" ;;
  *) echo "usage: $0 [--dry-run]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."

# Without this list nothing can be called unused, so a failure here stops the script.
# lsof exits with 1 when it cannot read some process, even with a good list.
busy="$(lsof -a -d cwd -Fn 2>/dev/null || true)"
[ -n "$busy" ] || { echo "Could not list the folders in use. Nothing removed." >&2; exit 1; }

closed="$(gh issue list --state closed --limit 1000 --json number --jq '.[].number')"

git worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r tree; do
  [[ "$tree" =~ /vassoura-worktrees/issue-([0-9]+)$ ]] || continue
  number="${BASH_REMATCH[1]}"
  [ -d "$tree" ] || continue # its disk is not connected
  grep -qx "$number" <<< "$closed" || continue

  if ! git -C "$tree" symbolic-ref -q HEAD > /dev/null; then
    echo "keep    issue-$number: no branch checked out"
    continue
  fi
  if grep -qE "^n$tree(/|\$)" <<< "$busy"; then
    echo "keep    issue-$number: in use"
    continue
  fi
  changes="$(git -C "$tree" status --porcelain --ignored)" || { echo "keep    issue-$number: git status failed"; continue; }
  # Build output, and what macOS leaves behind, can go. Anything else might be the only copy.
  other="$(grep -vE '^!! (.*/)?(\._[^/]*|\.DS_Store|\.build/|\.swiftpm/|build/|DerivedData/|xcuserdata/|__pycache__/)$' <<< "$changes" || true)"
  if [ -n "$other" ]; then
    echo "keep    issue-$number: has files that are not committed"
    continue
  fi
  if [ -n "$dry" ]; then
    echo "would remove  issue-$number"
    continue
  fi
  build="/tmp/vassoura-build-$(printf '%s' "$(cd "$tree" && pwd -P)" | cksum | cut -d' ' -f1)"
  # No --force: git refuses too if something changed since the check above.
  if git worktree remove "$tree"; then
    rm -rf "$build"
    echo "removed issue-$number"
  else
    echo "keep    issue-$number: git could not remove it"
  fi
done
