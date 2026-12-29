#!/usr/bin/env bash
# Runs the checks CI runs, and prints only the results and the failures.
#   scripts/verify.sh                      everything: do this before opening a pull request
#   scripts/verify.sh CleanKit AppFeature  lint and the tests of these modules, while working
# Full logs stay in the folder it prints. Exits with 1 if a check fails.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
root="$(pwd -P)"

only=()
for module in "$@"; do
  # xcodebuild accepts a target that does not exist, and runs nothing.
  [ -d "Packages/Tests/${module}Tests" ] || { echo "No tests for '$module' in Packages/Tests." >&2; exit 2; }
  only+=("-only-testing:${module}Tests")
done

# Outside the worktree: on an exFAT disk macOS adds `._` files that break the localization
# check. One folder per worktree, so the next build is incremental.
work="/tmp/vassoura-build-$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
logs="$work/logs"
mkdir -p "$logs" || exit 2
rm -f "$logs"/*.log
failed=0

# report <name> <exit status> <log> <pattern of the lines worth reading>
report() {
  if [ "$2" -eq 0 ]; then
    echo "PASS  $1"
    return
  fi
  failed=1
  echo "FAIL  $1  ($3)"
  { grep -E "$4" "$3" || tail -n 15 "$3"; } | awk '!seen[$0]++' | head -n 30 | cut -c1-300
}

swiftlint lint --strict --quiet > "$logs/lint.log" 2>&1 &
lint_pid=$!
python3 -m unittest discover -s scripts/localization > "$logs/localization-tests.log" 2>&1 &
unit_pid=$!

xcodebuild test -workspace Vassoura.xcworkspace -scheme Vassoura \
  -destination 'platform=macOS' -skipMacroValidation -skipPackagePluginValidation \
  -derivedDataPath "$work/derived" ${only[@]+"${only[@]}"} \
  SWIFT_EMIT_LOC_STRINGS=YES CODE_SIGN_IDENTITY=- > "$logs/test.log" 2>&1
tests=$?
count="$(sed -nE 's/.*Test run with ([0-9]+) tests?.*/\1/p' "$logs/test.log" | awk '{s+=$1} END {print s+0}')"
if [ "$tests" -eq 0 ] && [ "$count" -eq 0 ]; then
  echo "error: no test ran" >> "$logs/test.log"
  tests=1
fi

wait "$lint_pid"; report "lint" $? "$logs/lint.log" 'error:|warning:'
wait "$unit_pid"; report "tests of the localization check" $? "$logs/localization-tests.log" '^(FAIL|ERROR|[A-Za-z]*Error):?'
report "build and tests ($count run)" "$tests" "$logs/test.log" 'error:|✘|TEST FAILED|BUILD FAILED'

if [ $# -gt 0 ]; then
  echo "SKIP  localization (only in a full run)"
elif grep -qE 'BUILD FAILED|Testing cancelled because the build failed' "$logs/test.log"; then
  echo "SKIP  localization (the build failed)"
else
  scripts/localization/check.py "$work/derived" > "$logs/localization.log" 2>&1
  report "localization" $? "$logs/localization.log" '.'
fi

echo "logs: $logs"
exit "$failed"
