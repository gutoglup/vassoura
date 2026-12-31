# Contributing to Vassoura

Thanks for your interest! Bug reports, rule ideas and feedback are very
welcome as issues.

## Contributor License Agreement

Vassoura is licensed under the [PolyForm Strict License 1.0.0](LICENSE.md).
To keep the project's licensing in one hand, **every code contribution
requires a signed Contributor License Agreement (CLA)** that transfers to
the author the rights needed to use, relicense and distribute your
contribution.

The CLA is not published yet. Until it is, pull requests from outside
contributors cannot be merged. Please open an issue instead.

## Suggesting a rule

Open an issue with the "Suggest a rule" form.

Rules live in `Packages/Sources/RulesKit/Resources/rules-*.json`. Each file has a
format `version`, and each rule carries its own `examples`: paths it must match
(`matching`) and look-alikes it must not (`other`). Its `explanation` is a key,
`rules.<rule id>.explanation`, with the English, Portuguese, Spanish, French, German and Japanese
sentences in
`Packages/Sources/RulesKit/Resources/Localizable.xcstrings`.

## Working on the code

- Run `./scripts/bootstrap.sh` once after cloning. It turns on the
  pre-commit hook that blocks secrets (requires `gitleaks`).
- Code, comments, commit messages and pull requests are in English.
- Text the app shows is localized: see [Localization](#localization).
- Commits follow [Conventional Commits](https://www.conventionalcommits.org)
  (`feat:`, `fix:`, `chore:`, `docs:`, `test:`, `refactor:`, `ci:`).
- Every pull request must pass CI: SwiftLint (`--strict`), the package
  tests, the app build and the secret scan. A merge to `main` runs only
  SwiftLint and the secret scan: see [The daily run](#the-daily-run).
- A pull request does one thing, with its tests: aim for 200 lines of code and
  tests, at most 400. `scripts/pr-size.sh` counts them. Split a larger change
  into a stack: see [docs/workflow.md](docs/workflow.md).
- `scripts/verify.sh` runs the lint, the tests and the localization check that
  CI runs. Add module names (`scripts/verify.sh CleanKit`) to test only those.
- Features depend on kits; kits never depend on features or SwiftUI.
- Nothing may delete files without the person's explicit review. Changes to
  cleanup code need a "never deletes" test.

### The daily run

`main` is built and tested once a day, at 06:17 UTC or later, and not on each
merge. Two pull requests that pass alone but break together are found then.
The run skips `Build and test` when nothing the build depends on changed since
the last daily run that passed. To test `main` now:
`gh workflow run ci.yml --ref main`.

When a daily run fails, it opens the issue "The daily CI run on main failed",
assigned to the repository owner, or comments on it if it is still open. Close
it once `main` is fixed. A run that no runner took opens no issue; the next day
tries again. The CI badge in the README shows the last daily run.

### When no macOS runner takes the job

`Build and test` can be cancelled after 15 minutes with `The job was not
acquired by Runner`. GitHub had no free macOS runner, and nothing was tested;
its own note on such jobs blames capacity constraints on macOS arm64. It is not
caused by parallel pull requests: it also happens with no other macOS job of
this account running.

[`rerun.yml`](.github/workflows/rerun.yml) reruns those jobs, up to 8 attempts
in all. Each lost attempt takes 15 minutes, so a pull request may wait a long
time. After the last attempt, rerun it later with
`gh run rerun <id> --failed`.

## Logging

A failure that changes what the person sees, or what the app keeps, is handled
or logged: no `try?` or empty `catch` that leaves no trace, and a failed load is
never shown as an empty result.

Log with `ModuleLog` from `LogKit` (`os.Logger`, one category per module):
`ModuleLog.scan.failure("The scan failed", error)`.

**Never log keys, folder names or personal paths.** `ModuleLog` takes a fixed
text and keeps only the type and code of an error, because descriptions often
name files. Don't add an API that takes a string built at run time, and don't
use `print` or your own `Logger`.

Write the text as a literal on the line of the call: that is how the
localization check knows it is never shown.

To read the log:
`log show --predicate 'subsystem == "io.github.gutoglup.Vassoura"' --last 1h`.

## Localization

Every string the app shows has an English, a Portuguese (`pt-BR`), a Spanish
(`es`, neutral wording), a French (`fr`), a German (`de`) and a Japanese (`ja`)
value in a string catalog, under a **semantic key**:
`<feature>.<screen or component>.<element>[.<state>]`.

- Each segment is in lowerCamelCase, with letters and digits only:
  `commandLine.copy.button`, `commandLine.copied`, `settings.ai.apiKey.save`,
  `folders.header.free.title`.
- The key names the meaning, not the English words, and stays when the text
  changes. No filler such as `component`.
- `common.…` (`common.cancel`) only when the meaning is the same everywhere.
- Each entry has a comment for translators.
- Arguments have names: `%(app)@ is open.` Counts use plural variations.

Each module that shows text has its own catalog in
`Packages/Sources/<module>/Resources/Localizable.xcstrings`, with keys added by
hand. Use the generated symbol, never the key:
`String(localized: .cleanRefusalAppRunning(app: name))`. A wrong or removed key
then fails the build. A new module needs
`resources: [.process("Resources")]` on its target in `Package.swift`.

`App/Localizable.xcstrings` is only for what the app target shows, as the titles
of its windows, named by key: `Window("app.window.disks.title", id: …)`. Keep
every language there, or the app loses the one left out.

`App/AppShortcuts.xcstrings` has the phrases that start the Shortcuts actions. The
system looks them up by the English phrase, so these keys are not semantic.

Symbols are internal to their module, so a `common.` key used by two modules
needs a shared module with public accessors. None exists yet.

CI checks the catalogs, and fails on a missing translation, a key that is not
semantic, a key no code uses and text written directly in a view. To run the
check, build with `SWIFT_EMIT_LOC_STRINGS=YES -derivedDataPath build` and then
`scripts/localization/check.py build`. Why it works this way:
[docs/localization.md](docs/localization.md).
