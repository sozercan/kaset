import unittest

from repo_lint import dependency_errors, secret_errors, shortcut_errors, shortcuts


class DependencyTests(unittest.TestCase):
    def test_only_approved_packages_pass(self):
        sparkle = '.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.8.1")'
        self.assertEqual(list(dependency_errors(sparkle)), [])
        self.assertEqual(len(list(dependency_errors(sparkle + '\n.package(url: "https://github.com/a/b.git", from: "1.0.0")'))), 1)
        self.assertEqual(len(list(dependency_errors('.package(path: "../Local")'))), 1)


class ShortcutTests(unittest.TestCase):
    def names(self, source):
        return [name for _offset, name in shortcuts(source)]

    def test_modifiers_and_special_keys(self):
        self.assertEqual(self.names('.keyboardShortcut("m", modifiers: [.command, .shift])'), ["⇧⌘M"])
        self.assertEqual(self.names('.keyboardShortcut("k")'), ["⌘K"])
        self.assertEqual(self.names(".keyboardShortcut(self.shortcut(.space, []))"), ["Space"])
        self.assertEqual(self.names(".keyboardShortcut(self.shortcut(.rightArrow, .command))"), ["⌘→"])
        self.assertEqual(self.names(".keyboardShortcut(.defaultAction)\n.keyboardShortcut(.escape)"), [])

    def test_reserved_and_undocumented_shortcuts_fail(self):
        self.assertIn("standard macOS", next(shortcut_errors("A.swift", '.keyboardShortcut("w")', "`⌘W`")))
        self.assertIn("missing", next(shortcut_errors("A.swift", '\n.keyboardShortcut("j")', "")))
        self.assertEqual(list(shortcut_errors("A.swift", '.keyboardShortcut("j")', "| `⌘J` | Jump |")), [])


class SecretTests(unittest.TestCase):
    def test_real_shapes_fail_and_placeholders_pass(self):
        self.assertEqual(len(list(secret_errors("a.json", '"key": "AIza' + "x" * 35 + '"'))), 1)
        self.assertEqual(len(list(secret_errors("a.swift", 'SAPISID="' + "a" * 16 + "/" + "b" * 17 + '"'))), 1)
        self.assertEqual(list(secret_errors("a.swift", 'SAPISID="test-cookie"; token = "mock-token"')), [])


if __name__ == "__main__":
    unittest.main()
