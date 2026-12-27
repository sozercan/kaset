import unittest

from repo_lint import (
    AGENT_TEXT_BUDGET, agent_text_errors, dependency_errors, link_errors, secret_errors, shared_state_errors, shortcut_errors, shortcuts,
)


class DependencyTests(unittest.TestCase):
    def test_rejected_url_is_not_printed(self):
        errors = list(dependency_errors('\n.package(url: "https://user:mock-token@example.com/a.git", from: "1.0.0")'))
        self.assertIn("Package.swift:2", errors[0])
        self.assertNotIn("mock-token", errors[0])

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
        self.assertEqual(self.names(".keyboardShortcut(.defaultAction)\n.keyboardShortcut(.escape, modifiers: [])"), [])
        self.assertEqual(self.names(".keyboardShortcut(.escape)\n.keyboardShortcut(.return)"), ["⌘Esc", "⌘Return"])

    def test_reserved_and_undocumented_shortcuts_fail(self):
        self.assertIn("standard macOS", next(shortcut_errors("A.swift", '.keyboardShortcut("w")', "`⌘W`")))
        self.assertIn("standard macOS", next(shortcut_errors("A.swift", '.keyboardShortcut("w", modifiers: .command, localization: .automatic)', "")))
        self.assertIn("missing", next(shortcut_errors("A.swift", '\n.keyboardShortcut("j")', "")))
        self.assertEqual(list(shortcut_errors("A.swift", '.keyboardShortcut("j")', "| `⌘J` | Jump |")), [])


class SecretTests(unittest.TestCase):
    def test_real_shapes_fail_and_placeholders_pass(self):
        self.assertEqual(len(list(secret_errors("a.json", '"key": "AIza' + "x" * 35 + '"'))), 1)
        self.assertEqual(len(list(secret_errors("a.swift", 'SAPISID="' + "a" * 16 + "/" + "b" * 17 + '"'))), 1)
        self.assertEqual(list(secret_errors("a.swift", 'SAPISID="test-cookie"; token = "mock-token"')), [])


class LinkTests(unittest.TestCase):
    def broken(self, path, source):
        return list(link_errors(path, source, {"docs/a.md", "Sources/App.swift", "README.md"}.__contains__))

    def test_dead_links_and_paths_fail(self):
        self.assertEqual(self.broken("docs/b.md", "[a](a.md#top) [r](../README.md) [w](https://x.y/z.md) [s](#s)"), [])
        self.assertIn("docs/b.md:2: docs/gone.md", self.broken("docs/b.md", "\n[a](gone.md)")[0])
        self.assertEqual(self.broken("README.md", "`Sources/App.swift`"), [])
        self.assertEqual(len(self.broken("README.md", "`Sources/Gone.swift`")), 1)

    def test_decision_records_keep_old_source_paths_but_not_dead_links(self):
        self.assertEqual(self.broken("docs/adr/1.md", "`Sources/Gone.swift`"), [])
        self.assertEqual(len(self.broken("docs/adr/1.md", "[a](gone.md)")), 1)

    def test_code_blocks_are_ignored(self):
        self.assertEqual(self.broken("README.md", "```md\n[a](gone.md)\n```\n"), [])


class AgentTextTests(unittest.TestCase):
    def test_all_agent_files_share_one_budget(self):
        self.assertEqual(list(agent_text_errors({"AGENTS.md": AGENT_TEXT_BUDGET, "docs/shortcuts.md": 9000})), [])
        for path in ("Sources/AGENTS.md", ".agents/skills/a/SKILL.md", ".claude/rules/a.md", ".cursor/rules/a.mdc", ".github/copilot-instructions.md"):
            self.assertEqual(len(list(agent_text_errors({"AGENTS.md": AGENT_TEXT_BUDGET, path: 1}))), 1, path)


class SharedStateTests(unittest.TestCase):
    def test_shared_pins_need_the_serial_suite(self):
        source = "SidebarPinnedItemsManager.shared.reset()"
        self.assertEqual(len(list(shared_state_errors("A.swift", source))), 1)
        self.assertEqual(list(shared_state_errors("A.swift", "extension LibraryMutationSerialTests {" + source)), [])


if __name__ == "__main__":
    unittest.main()
