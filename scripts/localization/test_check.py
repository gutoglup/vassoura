import json
import pathlib
import tempfile
import unittest

import check


class CheckTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repository = pathlib.Path(folder.name).resolve()
        self.derived = self.repository / "derived"

    def write(self, path, text):
        file = self.repository / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)
        return file

    def run_check(self, swift, extracted, catalog):
        source = self.write("Packages/Sources/AppFeature/View.swift", swift)
        entries = [
            {"key": key, "location": {"startingLine": line, "startingColumn": column}}
            for key, line, column in extracted
        ]
        self.write(
            "derived/Build/Intermediates.noindex/VassouraKit.build/View.stringsdata",
            json.dumps({"source": str(source), "tables": {"Localizable": entries}}),
        )
        strings = {key: self.entry() for key in catalog}
        self.write("App/Localizable.xcstrings", json.dumps({"strings": strings}))
        return check.check(self.derived, self.repository)

    def entry(
        self, english="Words", portuguese="Palavras", spanish="Palabras", german="Wörter", japanese="言葉", french="Mots", comment="Where it shows."
    ):
        values = {"de": german, "en": english, "es": spanish, "fr": french, "ja": japanese, "pt-BR": portuguese}
        localizations = {
            language: {"stringUnit": {"state": "translated", "value": value}}
            for language, value in values.items()
            if value is not None
        }
        return {"comment": comment, "localizations": localizations}

    def run_semantic(self, app=None, module=None, swift="", extracted=()):
        """The catalogs as given, beside one string that is always fine."""
        source = self.write("Packages/Sources/AppFeature/View.swift", 'Text("app.kept")\n')
        self.write("Packages/Sources/CleanKit/Clean.swift", swift)
        entries = [{"key": key, "location": {"startingLine": 1, "startingColumn": 6}} for key in ["app.kept", *extracted]]
        self.write(
            "derived/Build/Intermediates.noindex/VassouraKit.build/View.stringsdata",
            json.dumps({"source": str(source), "tables": {"Localizable": entries}}),
        )
        strings = {"app.kept": self.entry(), **(app or {})}
        self.write("App/Localizable.xcstrings", json.dumps({"strings": strings}))
        if module is not None:
            self.write("Packages/Sources/CleanKit/Resources/Localizable.xcstrings", json.dumps({"strings": module}))
        return check.check(self.derived, self.repository)

    def test_accepts_a_semantic_key_of_the_app(self):
        result = self.run_semantic(app={"common.cancel": self.entry()}, extracted=["common.cancel"])
        self.assertEqual(result, [])

    def test_requires_every_language_for_a_semantic_key(self):
        missing = [
            ("de", {"german": None}),
            ("en", {"english": None}),
            ("es", {"spanish": None}),
            ("fr", {"french": None}),
            ("ja", {"japanese": None}),
            ("pt-BR", {"portuguese": None}),
        ]
        for language, values in missing:
            entry = self.entry(**values)
            with self.subTest(language):
                problems = self.run_semantic(app={"common.cancel": entry}, extracted=["common.cancel"])
                self.assertEqual(
                    problems, [f"App/Localizable.xcstrings: not translated to {language}: 'common.cancel'"]
                )

    def test_requires_the_languages_of_a_key_no_code_uses(self):
        module = {"clean.refusal.missing": self.entry(english=None)}
        problems = self.run_semantic(module=module)
        self.assertEqual(len(problems), 2)
        self.assertIn("not translated to en", problems[0])
        self.assertIn("no code uses", problems[1])

    def test_finds_the_use_of_a_symbol_in_its_module(self):
        module = {"clean.refusal.appRunning": self.entry("%(app)@ is open", "%(app)@ está aberto", "%(app)@ está abierto", "%(app)@ läuft", "%(app)@が実行中", "%(app)@ est ouvert")}
        swift = "String(localized: .cleanRefusalAppRunning(app: app))\n"
        self.assertEqual(self.run_semantic(module=module, swift=swift), [])

    def test_ignores_the_file_of_generated_symbols(self):
        generated = self.write("derived/GeneratedStringSymbols_Localizable.swift", "")
        entries = [{"key": "clean.old", "location": {"startingLine": 1, "startingColumn": 1}}]
        self.write(
            "derived/Build/Intermediates.noindex/VassouraKit.build/Symbols.stringsdata",
            json.dumps({"source": str(generated), "tables": {"Localizable": entries}}),
        )
        problems = self.run_semantic(module={"clean.old": self.entry()})
        where = "Packages/Sources/CleanKit/Resources/Localizable.xcstrings"
        self.assertEqual(problems, [f"{where}: no code uses the entry 'clean.old'"])

    def test_refuses_a_literal_key_of_a_module_catalog(self):
        module = {"clean.refusal.missing": self.entry()}
        problems = self.run_semantic(
            module=module, swift=".cleanRefusalMissing", extracted=["clean.refusal.missing"]
        )
        self.assertEqual(len(problems), 1)
        self.assertIn("use the generated symbol .cleanRefusalMissing", problems[0])

    def test_refuses_an_old_key_in_a_module_catalog(self):
        problems = self.run_semantic(module={"The folder is gone.": self.entry()})
        self.assertEqual(len(problems), 1)
        self.assertIn("not a semantic key", problems[0])

    def test_requires_the_same_arguments_and_a_comment(self):
        entry = self.entry("%(app)@ is open", "Está aberto", "%(app)@ está abierto", "%(app)@ läuft", "%(app)@が実行中", "%(app)@ est ouvert", comment="")
        problems = self.run_semantic(module={"clean.open": entry}, swift=".cleanOpen(app: app)")
        self.assertEqual(len(problems), 2)
        self.assertIn("no comment", problems[0])
        self.assertIn("different arguments", problems[1])

    def test_reads_plural_variations(self):
        def forms(one, other):
            unit = lambda value: {"stringUnit": {"state": "translated", "value": value}}
            return {"variations": {"plural": {"one": unit(one), "other": unit(other)}}}

        entry = {
            "comment": "Folders found.",
            "localizations": {
                "de": forms("Ein Ordner", "%lld Ordner"),
                "en": forms("One folder", "%lld folders"),
                "es": forms("Una carpeta", "%lld carpetas"),
                "fr": forms("Un dossier", "%lld dossiers"),
                "ja": forms("%lld個のフォルダ", "%lld個のフォルダ"),
                "pt-BR": forms("Uma pasta", "%lld pastas"),
            },
        }
        result = self.run_semantic(module={"clean.folders": entry}, swift=".cleanFolders(3)")
        self.assertEqual(result, [])

    def test_looks_for_keys_built_at_run_time_in_the_catalog_of_rules(self):
        rules = {"rules": [{"explanation": "rules.a.explanation"}, {"explanation": "rules.b.explanation"}]}
        self.write("Packages/Sources/RulesKit/Resources/rules-a.json", json.dumps(rules))
        catalog = {"rules.a.explanation": self.entry()}
        self.write("Packages/Sources/RulesKit/Resources/Localizable.xcstrings", json.dumps({"strings": catalog}))
        problems = self.run_semantic()
        self.assertEqual(
            problems,
            ["Packages/Sources/RulesKit/Resources/rules-a.json: not in the catalog of RulesKit: 'rules.b.explanation'"],
        )

    def test_passes_when_every_string_is_in_the_catalog(self):
        self.assertEqual(self.run_check('Text("scan.again.button")\n', [("scan.again.button", 1, 6)], ["scan.again.button"]), [])

    def test_lists_a_key_that_is_missing(self):
        problems = self.run_check('Text("Scan again")\n', [("Scan again", 1, 6)], [])
        self.assertEqual(len(problems), 1)
        self.assertIn("not in the catalog: 'Scan again'", problems[0])

    def test_refuses_an_english_sentence_as_a_key_of_the_app(self):
        problems = self.run_check('Text("Scan again")\n', [("Scan again", 1, 6)], ["Scan again"])
        self.assertEqual(problems, ["App/Localizable.xcstrings: not a semantic key: 'Scan again'"])

    def test_finds_words_the_compiler_did_not_take(self):
        swift = 'Text("app.kept")\nreturn "Nothing yet"\n'
        problems = self.run_check(swift, [("app.kept", 1, 6)], ["app.kept"])
        self.assertEqual(len(problems), 1)
        self.assertIn("View.swift:2: shown as written", problems[0])

    def test_finds_words_inside_an_interpolation_and_after_accents(self):
        swift = 'Text("é \\(name ?? "Some folder")")\n'
        problems = self.run_check(swift, [("app.kept", 1, 6)], ["app.kept"])
        self.assertEqual(len(problems), 1)
        self.assertIn("'Some folder'", problems[0])

    def test_ignores_comments_previews_identifiers_and_exceptions(self):
        swift = (
            '// "Not a string"\n'
            'Image(systemName: "lock.fill")\n'
            'let company = "Anthropic"\n'
            'Text("app.kept")\n'
            '#Preview("Limited mode") {\n'
            '  Row(name: "Sample folder")\n'
            "}\n"
        )
        self.assertEqual(self.run_check(swift, [("app.kept", 4, 6)], ["app.kept"]), [])

    def test_ignores_the_text_of_a_log_message_only(self):
        swift = 'Text("app.kept")\nModuleLog.app.failure("The scan failed", error)\nshow("The scan failed")\n'
        problems = self.run_check(swift, [("app.kept", 1, 6)], ["app.kept"])
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("View.swift:3: shown as written", problems[0])

    def test_ignores_the_files_macos_adds_on_exfat_disks(self):
        folders = ["App", "Packages/Sources/CleanKit", "derived/Build/Intermediates.noindex/VassouraKit.build"]
        for path in [
            f"{folders[0]}/._View.swift",
            f"{folders[1]}/._Clean.swift",
            f"{folders[1]}/Resources/._Localizable.xcstrings",
            f"{folders[2]}/._View.stringsdata",
        ]:
            self.write(path, "").write_bytes(b"\x00\x05\x16\x07\xb0")
        self.assertEqual(self.run_semantic(module={}), [])

    def test_reports_an_entry_no_code_uses(self):
        problems = self.run_check('Text("app.kept")\n', [("app.kept", 1, 6)], ["app.kept", "app.old"])
        self.assertEqual(problems, ["App/Localizable.xcstrings: no code uses the entry 'app.old'"])

    def run_phrases(self, phrases, extracted=("Open ${applicationName}",)):
        self.write("App/AppShortcuts.xcstrings", json.dumps({"strings": phrases}))
        swift = 'AppShortcut(phrases: ["Open \\(.applicationName)"])\n'
        return self.run_check(swift + 'Text("app.kept")\n', [("app.kept", 2, 6), *((key, 9, 9) for key in extracted)], ["app.kept"])

    def phrase(self, **changed):
        texts = dict.fromkeys(["english", "portuguese", "spanish", "german", "japanese", "french"], "Go ${applicationName}")
        return self.entry(**{**texts, **changed})

    def test_accepts_a_phrase_of_siri_in_its_catalog(self):
        self.assertEqual(self.run_phrases({"Open ${applicationName}": self.phrase()}), [])

    def test_refuses_a_phrase_that_is_in_no_catalog(self):
        problems = self.run_phrases({})
        self.assertEqual(len(problems), 2, problems)
        self.assertIn("not in the catalog", problems[0])
        self.assertIn("shown as written", problems[1])

    def test_requires_the_languages_and_the_app_name_of_a_phrase(self):
        problems = self.run_phrases({"Open ${applicationName}": self.phrase(german=None, french="Ouvrir")})
        self.assertEqual(len(problems), 2, problems)
        self.assertIn("not translated to de", problems[0])
        self.assertIn("needs ${applicationName} once in fr", problems[1])

    def test_reports_a_phrase_no_code_uses(self):
        phrases = {"Open ${applicationName}": self.phrase(), "Close ${applicationName}": self.phrase()}
        self.assertEqual(
            self.run_phrases(phrases),
            ["App/AppShortcuts.xcstrings: no code uses the entry 'Close ${applicationName}'"],
        )


if __name__ == "__main__":
    unittest.main()
