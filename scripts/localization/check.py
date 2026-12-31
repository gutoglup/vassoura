#!/usr/bin/env python3
"""Fails when text the app shows is missing from the string catalog.

Run after a build with SWIFT_EMIT_LOC_STRINGS=YES:

    scripts/localization/check.py <derived data path>

Keys are semantic (`feature.screen.element`). Each module keeps its own catalog
in Packages/Sources/<module>/Resources/, used through the symbols Xcode generates
from it. App/Localizable.xcstrings, read from the main bundle, has only what the
app target shows, as the titles of its windows.
App/AppShortcuts.xcstrings has the phrases of Siri, whose keys must be the phrases.
Widget/Localizable.xcstrings has the text of the widget, read by key like the app's.

It checks four things:
- every key the compiler found is in one of the catalogs of App, and every key
  built at run time is in the catalog of RulesKit;
- every key is semantic, with English, Portuguese, Spanish, French, German and
  Japanese values that take the same arguments, and a comment for translators;
- no interface module keeps words in a literal the compiler did not take for
  localizable, as `return "Nothing yet"` from a function returning String;
- no catalog entry is left unused.

A symbol that does not exist fails the build, so there is nothing to check here.
"""

import json
import pathlib
import re
import sys

# English is in the catalog too: without it, the key shows.
LANGUAGES = ["de", "en", "es", "fr", "ja", "pt-BR"]
SEMANTIC = re.compile(r"[a-z][A-Za-z0-9]*(\.[a-z][A-Za-z0-9]*)+")
ARGUMENT = re.compile(r"%(?:(\d+)\$)?(?:\((\w+)\))?(@|lld|d|lf|f)")

# Modules that put words on screen. The others hold SQL, prompts and paths.
INTERFACE = ["App", "Packages/Sources/AlertKit", "Packages/Sources/AppFeature", "Packages/Sources/DesignSystem"]

# Literals in those modules that are the same in every language.
EXCEPTIONS = {
    "./svc.sh stop\\n./svc.sh start",  # commands to type
    "Anthropic",  # a company
    "LM Studio",  # an app
    "Ollama",  # an app
    "Vassoura",  # the app
}

# Words: two in a row, or a single capitalized one.
WORDS = re.compile(r"[A-Za-z]{2,},? [A-Za-z]{2,}")
ONE_WORD = re.compile(r"[A-Z][a-z]{2,}[.…]?")


def literals(source):
    """(line, UTF-8 column, text) of every string literal, those inside an
    interpolation too. Interpolations show as \\x01 in the text around them."""
    found = []

    def position(index):
        start = source.rfind("\n", 0, index) + 1
        return source.count("\n", 0, index) + 1, len(source[start:index].encode()) + 1

    def code(index, inside_interpolation):
        depth = 0
        while index < len(source):
            if source.startswith("//", index):
                end = source.find("\n", index)
                index = len(source) if end < 0 else end
            elif source.startswith("/*", index):
                end = source.find("*/", index + 2)
                index = len(source) if end < 0 else end + 2
            elif opening := re.compile(r'(#*)("""|")').match(source, index):
                index = string(index, *opening.groups())
            else:
                if source[index] == "(":
                    depth += 1
                elif source[index] == ")":
                    if inside_interpolation and depth == 0:
                        return index + 1
                    depth -= 1
                index += 1
        return index

    def string(start, hashes, quote):
        index = start + len(hashes) + len(quote)
        text = ""
        while index < len(source) and not source.startswith(quote + hashes, index):
            if source.startswith("\\" + hashes + "(", index):
                index = code(index + len(hashes) + 2, True)
                text += "\x01"
            else:
                step = 2 if source[index] == "\\" and not hashes else 1
                text += source[index : index + step]
                index += step
        found.append((*position(start), text))
        return index + len(quote) + len(hashes)

    code(0, False)
    return found


def preview_lines(source):
    """Lines of the #Preview blocks, whose sample text nobody ships."""
    lines, inside = set(), False
    for number, line in enumerate(source.split("\n"), 1):
        inside = inside or line.startswith("#Preview")
        if inside:
            lines.add(number)
            inside = line != "}"
    return lines


def looks_like_words(text):
    plain = re.sub(r"\x01|\\.", "", text).strip()
    return bool(WORDS.search(plain) or ONE_WORD.fullmatch(plain))


def find(folder, pattern):
    """Files in order, without the `._` ones macOS adds beside each file on exFAT disks."""
    return sorted(file for file in folder.glob(pattern) if not file.name.startswith("._"))


def extracted(derived_data, repository):
    """Keys the compiler found, and where: {source: {(line, column)}}."""
    keys, places = {}, {}
    for target in ["Vassoura", "VassouraKit"]:
        folder = derived_data / "Build/Intermediates.noindex" / f"{target}.build"
        for file in find(folder, "**/*.stringsdata"):
            data = json.loads(file.read_text())
            source = pathlib.Path(data["source"]).resolve()
            # The file of generated symbols names every key of a catalog, used or not.
            # A file deleted since an earlier build leaves its strings behind.
            generated = source.name.startswith("GeneratedStringSymbols")
            if generated or not source.is_file() or not source.is_relative_to(repository):
                continue
            for entry in (e for table in data.get("tables", {}).values() for e in table):
                location = entry["location"]
                places.setdefault(source, set()).add((location["startingLine"], location["startingColumn"]))
                keys.setdefault(entry["key"], f"{source.relative_to(repository)}:{location['startingLine']}")
    return keys, places


def runtime_keys(repository):
    """Keys the code builds while running, which the compiler can't see."""
    keys = {}
    for file in find(repository / "Packages/Sources/RulesKit/Resources", "rules-*.json"):
        for rule in json.loads(file.read_text())["rules"]:
            keys[rule["explanation"]] = str(file.relative_to(repository))
    return keys


# What goes before the text of a log message, which never reaches the screen.
LOGGED = re.compile(r'ModuleLog\.\w+\.(?:failure|readFailure)\(\s*"$')


# What App Intents puts in a phrase for the name of the app, `\(.applicationName)` in the code.
APP_NAME = "${applicationName}"


def phrase_problems(phrases, keys):
    """What is wrong with the phrases of Siri."""
    for key, entry in sorted(phrases.items()):
        yield from entry_problems(key, entry)
        for language, value in entry.get("localizations", {}).items():
            if any(unit.get("value", "").count(APP_NAME) != 1 for unit in units(value)):
                yield f"needs {APP_NAME} once in {language}: {key!r}"
        if key not in keys:
            yield f"no code uses the entry {key!r}"


def hidden(places, repository, phrases=()):
    # The compiler reports a phrase at the line of `appShortcuts`, not at its own.
    spoken = {phrase.replace(APP_NAME, "\x01") for phrase in phrases}
    for module in INTERFACE:
        for file in find(repository / module, "**/*.swift"):
            source = file.read_text()
            previews = preview_lines(source)
            for line, column, text in literals(source):
                if line in previews or (line, column) in places.get(file.resolve(), set()):
                    continue
                before = source.split("\n")[line - 1].encode()[: column].decode(errors="ignore")
                if LOGGED.search(before):
                    continue
                if text not in EXCEPTIONS and text not in spoken and looks_like_words(text):
                    yield f"{file.relative_to(repository)}:{line}", text.replace("\x01", "\\(…)")


def read_catalog(file):
    return json.loads(file.read_text())["strings"]


def package_catalogs(repository):
    """{module folder: (catalog file, its strings)} of the modules that moved."""
    files = find(repository / "Packages/Sources", "*/Resources/*.xcstrings")
    return {file.parents[1]: (file, read_catalog(file)) for file in files}


def units(localization):
    """The string units of one language, those of plural variations too."""
    if isinstance(localization, dict):
        for name, value in localization.items():
            if name == "stringUnit":
                yield value
            else:
                yield from units(value)


def arguments(text):
    """What a value takes: by name, or by position (`%2$@` is the second)."""
    found = ARGUMENT.findall(text)
    return {(name or position or str(index), kind) for index, (position, name, kind) in enumerate(found, 1)}


def entry_problems(key, entry):
    """What is wrong with the entry of a semantic key."""
    if not entry.get("comment"):
        yield f"no comment for translators: {key!r}"
    taken = {}
    for language in LANGUAGES:
        found = list(units(entry.get("localizations", {}).get(language, {})))
        if not found or any(unit.get("state") != "translated" or not unit.get("value") for unit in found):
            yield f"not translated to {language}: {key!r}"
        else:
            # A plural form may leave the number out, so all the forms count together.
            taken[language] = set().union(*(arguments(unit["value"]) for unit in found))
    if len({frozenset(value) for value in taken.values()}) > 1:
        yield f"the languages take different arguments: {key!r}"


def symbol(key):
    """The name Xcode gives the symbol of a key: `a.bC.d` is `aBCD`."""
    first, *rest = re.split(r"[^A-Za-z0-9]+", key)
    return first[:1].lower() + first[1:] + "".join(part[:1].upper() + part[1:] for part in rest)


def check(derived_data, repository):
    """The problems found."""
    app_file = repository / "App/Localizable.xcstrings"
    catalog = read_catalog(app_file)
    widget_file = repository / "Widget/Localizable.xcstrings"
    widget = read_catalog(widget_file) if widget_file.is_file() else {}
    phrases_file = repository / "App/AppShortcuts.xcstrings"
    phrases = read_catalog(phrases_file) if phrases_file.is_file() else {}
    keys, places = extracted(derived_data, repository)
    if not keys:
        sys.exit("No extracted strings. Build with SWIFT_EMIT_LOC_STRINGS=YES first.")
    modules = package_catalogs(repository)
    built = runtime_keys(repository)
    rules_file, rules = modules.get(repository / "Packages/Sources/RulesKit", (None, {}))

    problems = []
    for key, where in sorted(built.items()):
        if key not in rules:
            problems.append(f"{where}: not in the catalog of RulesKit: {key!r}")
    for key, where in sorted(keys.items()):
        if key in catalog or key in widget or key in phrases:
            continue
        if any(key in strings for _, strings in modules.values()):
            # A literal is looked up in the app's catalog, so the key would show.
            problems.append(f"{where}: use the generated symbol .{symbol(key)}, not the key {key!r}")
        else:
            problems.append(f"{where}: not in the catalog: {key!r}")

    catalogs = [(app_file, catalog, None), (widget_file, widget, None)]
    catalogs += [(file, strings, module) for module, (file, strings) in modules.items()]
    for file, strings, module in catalogs:
        # The app's catalog is read by key, a module's by the symbol of the key.
        code = "" if module is None else "".join(source.read_text() for source in find(module, "**/*.swift"))
        where = file.relative_to(repository)
        for key, entry in sorted(strings.items()):
            if not SEMANTIC.fullmatch(key):
                problems.append(f"{where}: not a semantic key: {key!r}")
                continue
            problems += [f"{where}: {text}" for text in entry_problems(key, entry)]
            if module is None:
                used = key in keys
            else:
                used = (file == rules_file and key in built) or re.search(rf"\.{symbol(key)}\b", code)
            if not used:
                problems.append(f"{where}: no code uses the entry {key!r}")

    where = phrases_file.relative_to(repository)
    problems += [f"{where}: {text}" for text in phrase_problems(phrases, keys)]

    for where, text in hidden(places, repository, phrases):
        problems.append(f"{where}: shown as written, use String(localized:): {text!r}")
    return problems


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    repository = pathlib.Path(__file__).resolve().parents[2]
    problems = check(pathlib.Path(sys.argv[1]).resolve(), repository)
    for problem in problems:
        print(f"error: {problem}")
    if problems:
        sys.exit(f"{len(problems)} localization problem(s).")
    print("Every string shown is in the catalog.")


if __name__ == "__main__":
    main()
