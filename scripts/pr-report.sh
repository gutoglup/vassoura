#!/usr/bin/env bash
# Builds the verification report of a pull request on this Mac, and publishes it as a PR artifact.
#   scripts/pr-report.sh generate <pr>     lint, tests, snapshots and report.md in a new /tmp folder
#   scripts/pr-report.sh publish <folder>  publishes that report on its pull request
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
usage() { echo "usage: $0 generate <pr> | publish <folder>" >&2; exit 2; }
[ $# -eq 2 ] || usage

publish() {
  local out="$1" pr oid head png
  pr="$(cat "$out/pr")"
  oid="$(cat "$out/oid")"
  head="$(cd "$here" && gh pr view "$pr" --json headRefOid --jq .headRefOid)"
  [ "$head" = "$oid" ] || { echo "PR #$pr moved since the report was made. Generate it again." >&2; exit 1; }
  local repo
  repo="$(cd "$here" && gh repo view --json nameWithOwner --jq .nameWithOwner)"
  local attach=()
  cd "$out"
  for png in png/*.png; do
    [ -e "$png" ] && attach+=(--attach "./$png")
  done
  gh pr-artifact publish "$pr" -R "$repo" --name verification-report --commit "$oid" \
    --body-file report.md ${attach[@]+"${attach[@]}"}
  gh pr-artifact list "$pr" -R "$repo"
}

generate() {
  local pr="$1" root oid out
  [[ "$pr" =~ ^[0-9]+$ ]] || usage
  cd "$here/.."
  root="$(pwd)"
  # The tests run the pull request's code on this Mac: never do that for a fork.
  [ "$(gh pr view "$pr" --json isCrossRepository --jq .isCrossRepository)" = "false" ] ||
    { echo "PR #$pr comes from a fork. Not running it here." >&2; exit 1; }
  oid="$(gh pr view "$pr" --json headRefOid --jq .headRefOid)"
  # No spaces in this path: LocalizationTests fails with them.
  out="$(mktemp -d /tmp/pr-report.XXXXXX)"
  mkdir "$out/png"
  echo "$pr" > "$out/pr"
  echo "$oid" > "$out/oid"
  git fetch -q origin "pull/$pr/head"
  git worktree add -q --detach "$out/repo" "$oid"
  # shellcheck disable=SC2064
  trap "git -C '$root' worktree remove --force '$out/repo'; rm -rf '$out/dd'" EXIT
  cd "$out/repo"

  local lint="Passed"
  swiftlint --strict > "$out/lint.log" 2>&1 || lint="**Failed**"

  local snapshots="no"
  local files
  # Read whole first: with pipefail, `grep -q` closing the pipe early can fail `gh`.
  files="$(gh pr view "$pr" --json files --jq '.files[].path')"
  if grep -qE 'Sources/(AppFeature/Folders|DesignSystem/)' <<< "$files"; then
    cp "$here/pr-report/FoldersSnapshots.swift" Packages/Tests/AppFeatureTests/PRSnapshotTests.swift
    snapshots="yes"
  fi

  local xc=(xcodebuild -workspace Vassoura.xcworkspace -scheme Vassoura -destination 'platform=macOS'
    -skipMacroValidation -skipPackagePluginValidation -derivedDataPath "$out/dd" CODE_SIGN_IDENTITY=-)
  if ! "${xc[@]}" build-for-testing > "$out/build.log" 2>&1; then
    [ "$snapshots" = "yes" ] || { echo "Build failed: $out/build.log" >&2; exit 1; }
    # The snapshot scenes may not fit this version of the view.
    rm Packages/Tests/AppFeatureTests/PRSnapshotTests.swift
    snapshots="broken"
    "${xc[@]}" build-for-testing > "$out/build.log" 2>&1 || { echo "Build failed: $out/build.log" >&2; exit 1; }
  fi

  local shots_pid="" tests="Passed"
  if [ "$snapshots" = "yes" ]; then
    TEST_RUNNER_SNAPSHOT_DIR="$out/png" "${xc[@]}" test-without-building -testLanguage en -testRegion US \
      -only-testing:AppFeatureTests/PRSnapshotTests > "$out/snapshots.log" 2>&1 &
    shots_pid=$!
  fi
  "${xc[@]}" test-without-building -skip-testing:AppFeatureTests/PRSnapshotTests \
    > "$out/test.log" 2>&1 || tests="**Failed**"
  if [ -n "$shots_pid" ]; then
    wait "$shots_pid" || snapshots="broken"
  fi
  local count
  count="$(sed -nE 's/.*Test run with ([0-9]+) tests?.*/\1/p' "$out/test.log" | awk '{s+=$1} END {print s+0}')"

  {
    echo "# Verification report: PR #$pr, $(date '+%Y-%m-%d %H:%M %z')"
    echo
    echo "Commit checked: \`$oid\`. Produced on a local Mac by \`scripts/pr-report.sh\`."
    echo
    echo "| Check | Result |"
    echo "| --- | --- |"
    echo "| \`swiftlint --strict\` | $lint |"
    echo "| \`xcodebuild test\`, scheme \`Vassoura\` | $tests ($count tests run) |"
    gh pr checks "$pr" --json name,bucket --jq '.[] | "| CI: \(.name) | \(.bucket) |"' || true
    echo
    if [ "$snapshots" = "yes" ]; then
      echo "## Snapshots of the Folders view"
      echo
      echo "Drawn by a temporary test with made-up folders. The app was not launched."
      local scene title
      for scene in size name search; do
        case "$scene" in
          size) title="Ordered by size" ;;
          name) title="Ordered by name" ;;
          search) title="Search for cach" ;;
        esac
        echo
        echo "### $title"
        echo
        echo "| Light | Dark |"
        echo "| --- | --- |"
        echo "| ![$title, light](./png/$scene-light.png) | ![$title, dark](./png/$scene-dark.png) |"
      done
    else
      echo "## No snapshots"
      echo
      if [ "$snapshots" = "broken" ]; then
        echo "The snapshot scenes could not be built or drawn for this commit."
      else
        echo "No snapshot scene covers the files this pull request changes."
      fi
    fi
    echo
    echo "## Not checked"
    echo
    echo "- The app was not run: window toolbar, menus, selection and animations were not looked at."
  } > "$out/report.md"
  echo "lint: $lint | tests: $tests ($count) | snapshots: $snapshots"
  echo "folder: $out"
}

case "$1" in
  generate) generate "$2" ;;
  publish) publish "$2" ;;
  *) usage ;;
esac
