"""The app's texts: every language has the same keys and placeholders, the core's and yt-dlp's errors are listed word
for word, and the licence list matches Cargo.lock.

Run: python3 -m unittest discover -s mobile/ios/Python
"""

import pathlib
import re
import unittest

IOS = pathlib.Path(__file__).resolve().parent.parent
ROOT = IOS.parent.parent
LANGUAGES = ("en", "ru", "es")
PAIR = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;\s*$')
ERRORS = "/* Errors of the core and yt-dlp"


def read(path):
    return path.read_text(encoding="utf-8")


def pairs(path):
    found = {}
    for number, line in enumerate(read(path).splitlines(), 1):
        if not line.strip() or line.strip().startswith("/*"):
            continue
        match = PAIR.match(line)
        assert match, f"{path}:{number} is not a line of a strings file"
        assert match[1] not in found, f"{path}:{number} repeats {match[1]!r}"
        found[match[1]] = match[2]
    return found


class AppTexts(unittest.TestCase):
    def test_languages_have_the_same_keys_and_placeholders(self):
        tables = sorted(IOS.glob("*/en.lproj/Localizable.strings"))
        self.assertEqual(len(tables), 3)
        for table in tables:
            folder = table.parent.parent
            english = pairs(table)
            for language in LANGUAGES[1:]:
                other = pairs(folder / f"{language}.lproj" / table.name)
                self.assertEqual(set(english), set(other), f"{folder.name} {language}")
                for key in english:
                    wanted = sorted(re.findall(r"%(?:lld|@|d)", key))
                    self.assertEqual(sorted(re.findall(r"%(?:lld|@|d)", other[key])), wanted, key)

    def test_texts_used_by_the_code_are_translated(self):
        known = pairs(IOS / "DevilMusic/en.lproj/Localizable.strings")
        for source in sorted((IOS / "DevilMusic").rglob("*.swift")):
            for text in re.findall(r'String\(localized: "((?:[^"\\]|\\u\{\w+\})*)"\)', read(source)):
                key = re.sub(r"\\u\{(\w+)\}", lambda code: chr(int(code[1], 16)), text)
                self.assertIn(key, known, source.name)

    def test_errors_are_the_words_of_the_core_and_the_bridge(self):
        sources = [*(ROOT / "mobile/core/src").glob("*.rs"), *(ROOT / "mobile/src-tauri/src").glob("*.rs"),
                   *(ROOT / "src-tauri/src").glob("music*.rs"), IOS / "Python/deviload_bridge.py"]
        words = "\n".join(read(source) for source in sources)
        section = read(IOS / "DevilMusic/en.lproj/Localizable.strings").split(ERRORS, 1)[1].split("/*", 1)[0]
        keys = [match[1] for match in map(PAIR.match, section.splitlines()) if match]
        self.assertGreater(len(keys), 40)
        for key in keys:
            self.assertTrue(f'"{key}"' in words or f'"{key}: ' in words, key)

    def test_licence_list_matches_the_lock_file(self):
        listed = re.findall(r"^([\w-]+) (\d\S*): ", read(IOS / "DevilMusic/Licenses/license-rust-crates.txt"), re.M)
        locked = set(re.findall(r'name = "([^"]+)"\nversion = "([^"]+)"', read(ROOT / "mobile/core/Cargo.lock")))
        self.assertGreater(len(listed), 100)
        self.assertEqual([crate for crate in listed if crate not in locked], [], "run scripts/crate-licenses.py")

    def test_licence_files_exist(self):
        names = re.findall(r'file: "([\w.-]+)"', read(IOS / "DevilMusic/Screens/LicensesView.swift"))
        self.assertGreaterEqual(len(names), 6)
        for name in names:
            self.assertTrue((IOS / f"DevilMusic/Licenses/{name}.txt").is_file(), name)


if __name__ == "__main__":
    unittest.main()
