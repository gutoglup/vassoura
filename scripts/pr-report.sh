#!/usr/bin/env bash
# Draws the screens a pull request changes, on this Mac, and publishes the snapshots as a PR artifact.
# Lint and tests are not part of it: CI shows them on the pull request.
#   scripts/pr-report.sh generate <pr> [<scenes.swift>]  snapshots and report.md in a new /tmp folder
#   scripts/pr-report.sh publish <folder>                publishes them on the pull request
# <scenes.swift> draws what the pull request changes: a suite `PRSnapshotTests` that calls `PRSnapshot.draw`,
# like pr-report/FoldersSnapshots.swift, which is used when the Folders view changes and no file is given.
# With neither, there is nothing to draw: `generate` says so and makes no folder.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
usage() { echo "usage: $0 generate <pr> [<scenes.swift>] | publish <folder>" >&2; exit 2; }
[ $# -eq 2 ] || { [ $# -eq 3 ] && [ "$1" = "generate" ]; } || usage

publish() {
  local out="$1" pr oid head png
  pr="$(cat "$out/pr")"
  oid="$(cat "$out/oid")"
  head="$(cd "$here" && gh pr view "$pr" --json headRefOid --jq .headRefOid)"
  [ "$head" = "$oid" ] || { echo "PR #$pr moved since the snapshots were made. Generate it again." >&2; exit 1; }
  local repo
  repo="$(cd "$here" && gh repo view --json nameWithOwner --jq .nameWithOwner)"
  local attach=()
  cd "$out"
  compgen -G "png/*-light.png" > /dev/null || { echo "No snapshots in $out." >&2; exit 1; }
  for png in png/*.png; do
    [ -e "$png" ] && attach+=(--attach "./$png")
  done
  gh pr-artifact publish "$pr" -R "$repo" --name snapshots --commit "$oid" \
    --body-file report.md "${attach[@]}"
  gh pr-artifact list "$pr" -R "$repo"
}

generate() {
  local pr="$1" scenes="${2:-}" root oid out dd
  [[ "$pr" =~ ^[0-9]+$ ]] || usage
  if [ -n "$scenes" ]; then
    [ -f "$scenes" ] || { echo "No such file: $scenes" >&2; exit 2; }
    scenes="$(cd "$(dirname "$scenes")" && pwd)/$(basename "$scenes")"
  fi
  cd "$here/.."
  root="$(pwd)"
  # Drawing runs the pull request's code on this Mac: never do that for a fork.
  [ "$(gh pr view "$pr" --json isCrossRepository --jq .isCrossRepository)" = "false" ] ||
    { echo "PR #$pr comes from a fork. Not running it here." >&2; exit 1; }
  if [ -z "$scenes" ]; then
    local files
    # Read whole first: with pipefail, `grep -q` closing the pipe early can fail `gh`.
    files="$(gh pr view "$pr" --json files --jq '.files[].path')"
    if ! grep -qE 'Sources/(AppFeature/Folders|DesignSystem/)' <<< "$files"; then
      echo "PR #$pr: no scenes given and the Folders view did not change. Nothing to publish."
      return
    fi
    scenes="$here/pr-report/FoldersSnapshots.swift"
  fi
  oid="$(gh pr view "$pr" --json headRefOid --jq .headRefOid)"
  out="$(mktemp -d /tmp/pr-report.XXXXXX)"
  mkdir "$out/png"
  # The build is large: keep it on the disk of the worktree, not in /tmp.
  dd="$root/build/$(basename "$out")"
  echo "$pr" > "$out/pr"
  echo "$oid" > "$out/oid"
  git fetch -q origin "pull/$pr/head"
  git worktree add -q --detach "$out/repo" "$oid"
  # shellcheck disable=SC2064
  trap "cd '$root'; git worktree remove --force '$out/repo'; rm -rf '$dd'" EXIT
  cd "$out/repo"

  local suite="Packages/Tests/AppFeatureTests"
  cp "$scenes" "$suite/PRSnapshotTests.swift"
  cp "$here/pr-report/SnapshotDrawing.swift" "$suite/PRSnapshotDrawing.swift"
  TEST_RUNNER_SNAPSHOT_DIR="$out/png" xcodebuild test -workspace Vassoura.xcworkspace -scheme Vassoura \
    -destination 'platform=macOS' -skipMacroValidation -skipPackagePluginValidation \
    -derivedDataPath "$dd" CODE_SIGN_IDENTITY=- -testLanguage en -testRegion US \
    -only-testing:AppFeatureTests/PRSnapshotTests > "$out/snapshots.log" 2>&1 ||
    { echo "The scenes did not build or draw: $out/snapshots.log" >&2; exit 1; }
  # A suite with another name runs nothing, and still passes.
  compgen -G "$out/png/*-light.png" > /dev/null ||
    { echo "Nothing was drawn. Is the suite named PRSnapshotTests? $out/snapshots.log" >&2; exit 1; }

  {
    echo "# Snapshots: PR #$pr"
    echo
    echo "Commit \`$oid\`, drawn with made-up data. The app was not launched: the toolbar, menus and"
    echo "animations are not shown."
    local light scene title
    for light in "$out"/png/*-light.png; do
      scene="$(basename "$light" -light.png)"
      # 1-ordered-by-size: "Ordered by size"
      title="$(sed -E 's/^[0-9]+-//; s/-/ /g' <<< "$scene")"
      title="$(tr '[:lower:]' '[:upper:]' <<< "${title:0:1}")${title:1}"
      echo
      echo "## $title"
      echo
      echo "| Light | Dark |"
      echo "| --- | --- |"
      echo "| ![$title, light](./png/$scene-light.png) | ![$title, dark](./png/$scene-dark.png) |"
    done
  } > "$out/report.md"
  echo "folder: $out"
}

case "$1" in
  generate) generate "$2" "${3:-}" ;;
  publish) publish "$2" ;;
  *) usage ;;
esac
