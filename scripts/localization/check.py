#!/usr/bin/env python3
"""Fails when text the app shows is missing from the string catalog.

Run after a build with SWIFT_EMIT_LOC_STRINGS=YES:

    scripts/localization/check.py <derived data path>

There are two kinds of catalog. App/Localizable.xcstrings is read from the main
bundle; its keys are semantic (`feature.screen.element`) or, until every module
has moved, the English text. A module that moved keeps its own catalog in
Packages/Sources/<module>/Resources/, with semantic keys only, used through the
symbols Xcode generates from them.

It checks four things:
- every key the compiler found is in App/Localizable.xcstrings and translated,
  and every key built at run time is in the catalog of RulesKit;
- every semantic key has an English and a Portuguese value that take the same
  arguments, and a comment for translators;
- no interface module keeps words in a literal the compiler did not take for
  localizable, as `return "Nothing yet"` from a function returning String;
- and it reports, without failing, catalog entries that no code uses.

A symbol that does not exist fails the build, so there is nothing to check here.
"""

import json
import pathlib
import re
import sys

LANGUAGES = ["pt-BR"]
# A semantic key has its English in the catalog too: without it, the key shows.
SEMANTIC_LANGUAGES = ["en", *LANGUAGES]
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


def extracted(derived_data, repository):
    """Keys the compiler found, and where: {source: {(line, column)}}."""
    keys, places = {}, {}
    for target in ["Vassoura", "VassouraKit"]:
        folder = derived_data / "Build/Intermediates.noindex" / f"{target}.build"
        for file in folder.rglob("*.stringsdata"):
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
    for file in sorted((repository / "Packages/Sources/RulesKit/Resources").glob("rules-*.json")):
        for rule in json.loads(file.read_text())["rules"]:
            keys[rule["explanation"]] = str(file.relative_to(repository))
    heuristics = repository / "Packages/Sources/RulesKit/OwnerHeuristics.swift"
    if heuristics.is_file():
        table = re.search(r"static let kinds = \[(.*?)\n  \]", heuristics.read_text(), re.S)
        if not table:
            sys.exit(f"The table of folder kinds moved: update {__file__}.")
        for value in re.findall(r':\s*"([^"]*)"', table[1]):
            keys[value] = str(heuristics.relative_to(repository))
    return keys


def hidden(places, repository):
    for module in INTERFACE:
        for file in sorted((repository / module).rglob("*.swift")):
            source = file.read_text()
            previews = preview_lines(source)
            for line, column, text in literals(source):
                if line in previews or (line, column) in places.get(file.resolve(), set()):
                    continue
                if text not in EXCEPTIONS and looks_like_words(text):
                    yield f"{file.relative_to(repository)}:{line}", text.replace("\x01", "\\(…)")


def read_catalog(file):
    return json.loads(file.read_text())["strings"]


def package_catalogs(repository):
    """{module folder: (catalog file, its strings)} of the modules that moved."""
    files = sorted((repository / "Packages/Sources").glob("*/Resources/*.xcstrings"))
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
    for language in SEMANTIC_LANGUAGES:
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
    """(problems, unused keys)."""
    app_file = repository / "App/Localizable.xcstrings"
    catalog = read_catalog(app_file)
    keys, places = extracted(derived_data, repository)
    if not keys:
        sys.exit("No extracted strings. Build with SWIFT_EMIT_LOC_STRINGS=YES first.")
    modules = package_catalogs(repository)
    built = runtime_keys(repository)
    # Once RulesKit has its own catalog, what it builds while running is read there.
    rules = modules.get(repository / "Packages/Sources/RulesKit")

    problems, unused = [], []
    if rules is None:
        keys = {**keys, **built}
    else:
        for key, where in sorted(built.items()):
            if key not in rules[1]:
                problems.append(f"{where}: not in the catalog of RulesKit: {key!r}")
    for key, where in sorted(keys.items()):
        if key in catalog:
            # A semantic key is checked with the rest of its catalog, below.
            if SEMANTIC.fullmatch(key):
                continue
            for language in LANGUAGES:
                unit = catalog[key].get("localizations", {}).get(language, {}).get("stringUnit", {})
                if unit.get("state") != "translated":
                    problems.append(f"{where}: not translated to {language}: {key!r}")
        elif any(key in strings for _, strings in modules.values()):
            # A literal is looked up in the app's catalog, so the key would show.
            problems.append(f"{where}: use the generated symbol .{symbol(key)}, not the key {key!r}")
        else:
            problems.append(f"{where}: not in the catalog: {key!r}")

    for key, entry in sorted(catalog.items()):
        if SEMANTIC.fullmatch(key):
            problems += [f"{app_file.relative_to(repository)}: {text}" for text in entry_problems(key, entry)]
    unused += sorted(set(catalog) - set(keys))

    for module, (file, strings) in modules.items():
        code = "".join(source.read_text() for source in sorted(module.rglob("*.swift")))
        where = file.relative_to(repository)
        for key, entry in sorted(strings.items()):
            if not SEMANTIC.fullmatch(key):
                problems.append(f"{where}: not a semantic key: {key!r}")
                continue
            problems += [f"{where}: {text}" for text in entry_problems(key, entry)]
            used_by_name = rules is not None and file == rules[0] and key in built
            if not used_by_name and not re.search(rf"\.{symbol(key)}\b", code):
                unused.append(key)

    for where, text in hidden(places, repository):
        problems.append(f"{where}: shown as written, use String(localized:): {text!r}")
    return problems, sorted(unused)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    repository = pathlib.Path(__file__).resolve().parents[2]
    problems, unused = check(pathlib.Path(sys.argv[1]).resolve(), repository)
    for key in unused:
        print(f"warning: no code uses the catalog entry {key!r}")
    for problem in problems:
        print(f"error: {problem}")
    if problems:
        sys.exit(f"{len(problems)} localization problem(s).")
    print("Every string shown is in the catalog.")


if __name__ == "__main__":
    main()
