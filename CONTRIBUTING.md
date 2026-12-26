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
(`matching`) and look-alikes it must not (`other`). A new explanation also needs
its Portuguese text in `App/Localizable.xcstrings`.

## Working on the code

- Run `./scripts/bootstrap.sh` once after cloning. It turns on the
  pre-commit hook that blocks secrets (requires `gitleaks`).
- Code, comments, commit messages and pull requests are in English.
- Text the app shows goes through `String(localized:)` or a SwiftUI view that
  takes a literal, with its Portuguese in `App/Localizable.xcstrings`. CI checks
  it; to run the check, build with
  `SWIFT_EMIT_LOC_STRINGS=YES -derivedDataPath build` and then
  `scripts/localization/check.py build`.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org)
  (`feat:`, `fix:`, `chore:`, `docs:`, `test:`, `refactor:`, `ci:`).
- Every pull request must pass CI: SwiftLint (`--strict`), the package
  tests, the app build and the secret scan.
- Features depend on kits; kits never depend on features or SwiftUI.
- Nothing may delete files without the person's explicit review. Changes to
  cleanup code need a "never deletes" test.
