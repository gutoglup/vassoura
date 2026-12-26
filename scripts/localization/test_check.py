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
        unit = {"pt-BR": {"stringUnit": {"state": "translated", "value": "x"}}}
        strings = {key: {"localizations": unit} for key in catalog}
        self.write("App/Localizable.xcstrings", json.dumps({"strings": strings}))
        return check.check(self.derived, self.repository)

    def test_passes_when_every_string_is_in_the_catalog(self):
        problems, unused = self.run_check('Text("Scan again")\n', [("Scan again", 1, 6)], ["Scan again"])
        self.assertEqual((problems, unused), ([], []))

    def test_lists_a_key_that_is_missing(self):
        problems, _ = self.run_check('Text("Scan again")\n', [("Scan again", 1, 6)], [])
        self.assertEqual(len(problems), 1)
        self.assertIn("not in the catalog: 'Scan again'", problems[0])

    def test_finds_words_the_compiler_did_not_take(self):
        swift = 'Text("Scan again")\nreturn "Nothing yet"\n'
        problems, _ = self.run_check(swift, [("Scan again", 1, 6)], ["Scan again"])
        self.assertEqual(len(problems), 1)
        self.assertIn("View.swift:2: shown as written", problems[0])

    def test_finds_words_inside_an_interpolation_and_after_accents(self):
        swift = 'Text("é \\(name ?? "Some folder")")\n'
        problems, _ = self.run_check(swift, [("é %@", 1, 6)], ["é %@"])
        self.assertEqual(len(problems), 1)
        self.assertIn("'Some folder'", problems[0])

    def test_ignores_comments_previews_identifiers_and_exceptions(self):
        swift = (
            '// "Not a string"\n'
            'Image(systemName: "lock.fill")\n'
            'let company = "Anthropic"\n'
            'Text("Kept")\n'
            '#Preview("Limited mode") {\n'
            '  Row(name: "Sample folder")\n'
            "}\n"
        )
        problems, _ = self.run_check(swift, [("Kept", 4, 6)], ["Kept"])
        self.assertEqual(problems, [])

    def test_reports_an_entry_no_code_uses(self):
        problems, unused = self.run_check('Text("Kept")\n', [("Kept", 1, 6)], ["Kept", "Old"])
        self.assertEqual((problems, unused), ([], ["Old"]))


if __name__ == "__main__":
    unittest.main()
