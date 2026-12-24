from pathlib import Path
import posixpath
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parent.parent
ALLOWED_DEPENDENCIES = {"https://github.com/sparkle-project/Sparkle"}
RESERVED_SHORTCUTS = {"⌘M", "⌘W", "⌘Q", "⌘H", "⌘,"}
SHORTCUT_DOC = "docs/keyboard-shortcuts.md"
MODIFIERS = {"control": "⌃", "option": "⌥", "shift": "⇧", "command": "⌘"}
KEYS = {
    ".space": "Space", ".leftArrow": "←", ".rightArrow": "→", ".upArrow": "↑", ".downArrow": "↓",
    ".escape": "Esc", ".return": "Return", ".tab": "Tab", ".delete": "Delete",
}
SHORTCUT = re.compile(
    r"\.(?:keyboardShortcut|shortcut)\(\s*(?P<key>\"[^\"]\"|\.\w+)\s*"
    r"(?:,\s*(?:modifiers:\s*)?(?P<modifiers>\[[^\]]*\]|\.\w+)\s*)?(?:,\s*localization:\s*\.\w+\s*)?\)"
)
SHORTCUT_ROLES = {".cancelAction", ".defaultAction"}
DIALOG_KEYS = {".escape", ".return"}
MARKDOWN_LINK = re.compile(r"\]\(<?(?P<target>[^)\s>]+)>?(?:\s+\"[^\"]*\")?\)")
CODE_FENCE = re.compile(r"^[ ]{0,3}(```+|~~~+).*?^[ ]{0,3}\1", re.MULTILINE | re.DOTALL)
SOURCE_PATH = re.compile(r"`(?P<target>(?:Sources|Tests|Scripts|docs|Extensions|worker|\.github)/[\w./+-]+)`")
AGENT_TEXT = re.compile(r"(?:^|/)(?:(?:AGENTS|CLAUDE|GEMINI|SKILL|copilot-instructions)\.md|\.cursorrules|\.windsurfrules|\.(?:agents|claude|cursor)/.+\.mdc?|\.github/instructions/.+\.md)$")
AGENT_TEXT_BUDGET = 2048
SHARED_PINS = "SidebarPinnedItemsManager.shared"
SERIAL_SUITE = "extension LibraryMutationSerialTests"
SECRETS = {
    "Google API key": re.compile(r"AIza[0-9A-Za-z_-]{35}"),
    "Google OAuth token": re.compile(r"ya29\.[0-9A-Za-z_-]{20,}"),
    "Google session cookie": re.compile(r"g\.a000[0-9A-Za-z_-]{20,}"),
    "SAPISID cookie": re.compile(r"SAPISID[\"'\s:=,]+[0-9A-Za-z_-]{16}/[0-9A-Za-z_-]{17}\b"),
    "SAPISIDHASH proof": re.compile(r"SAPISIDHASH\s+1[6-9]\d{8}_[0-9a-f]{40}\b"),
}


def dependency_errors(manifest):
    for match in re.finditer(r"\.package\(\s*(?:name:\s*\"[^\"]*\",\s*)?(?:url|path|id):\s*\"([^\"]+)\"", manifest):
        if match[1].removesuffix(".git") not in ALLOWED_DEPENDENCIES:
            yield f"Package.swift:{manifest.count(chr(10), 0, match.start(1)) + 1}: new dependency; get the maintainer's approval, then add it to ALLOWED_DEPENDENCIES"


def shortcuts(source):
    for match in SHORTCUT.finditer(source):
        key, modifiers = match["key"], match["modifiers"]
        if key in SHORTCUT_ROLES or (key in DIALOG_KEYS and modifiers is None):
            continue
        names = {"command"} if modifiers is None else set(re.findall(r"\.(\w+)", modifiers))
        symbol = KEYS.get(key, key.strip('".').upper())
        yield match.start(), "".join(glyph for name, glyph in MODIFIERS.items() if name in names) + symbol


def shortcut_errors(path, source, documented):
    for offset, shortcut in shortcuts(source):
        location = f"{path}:{source.count(chr(10), 0, offset) + 1}"
        if shortcut in RESERVED_SHORTCUTS:
            yield f"{location}: {shortcut} is a standard macOS shortcut; choose another"
        elif f"`{shortcut}`" not in documented:
            yield f"{location}: {shortcut} is missing from {SHORTCUT_DOC}"


def secret_errors(path, source):
    for name, pattern in SECRETS.items():
        for match in pattern.finditer(source):
            line = source.count("\n", 0, match.start()) + 1
            yield f"{path}:{line}: possible {name}; replace it with a placeholder such as \"test-cookie\""


def link_errors(path, source, exists):
    prose = CODE_FENCE.sub(lambda match: "\n" * match[0].count("\n"), source)
    references = [
        (match.start(), posixpath.normpath(posixpath.join(posixpath.dirname(path), target)))
        for match in MARKDOWN_LINK.finditer(prose)
        if (target := match["target"].split("#")[0]) and not re.match(r"[a-z][a-z0-9+.-]*:|/", target)
    ]
    if not path.startswith("docs/adr/"):
        references += [(match.start(), match["target"].rstrip("/")) for match in SOURCE_PATH.finditer(prose)]
    for offset, target in sorted(references):
        if not exists(target):
            yield f"{path}:{prose.count(chr(10), 0, offset) + 1}: {target} does not exist; fix or delete the reference"


def agent_text_errors(sizes):
    counted = {path: size for path, size in sizes.items() if AGENT_TEXT.search(path)}
    total = sum(counted.values())
    if total > AGENT_TEXT_BUDGET:
        yield (
            f"{', '.join(sorted(counted))}: {total} bytes of agent instructions exceed {AGENT_TEXT_BUDGET}; "
            "turn the rule into a check, or raise the budget with evidence as in ADR-0063"
        )


def shared_state_errors(path, source):
    if SHARED_PINS in source and SERIAL_SUITE not in source:
        yield f"{path}: tests that use {SHARED_PINS} race with other suites; put them in an {SERIAL_SUITE}"


def tracked_files():
    listing = subprocess.run(
        ["git", "ls-files", "-co", "--exclude-standard", "-z"], cwd=ROOT, capture_output=True, encoding="utf-8", check=True
    ).stdout
    return sorted(path for path in set(listing.split("\0")) if path and (ROOT / path).is_file())


def text(path):
    try:
        return (ROOT / path).read_text(encoding="utf-8")
    except UnicodeDecodeError:
        return ""


def errors():
    files = tracked_files()
    yield from dependency_errors(text("Package.swift"))
    documented = text(SHORTCUT_DOC)
    yield from agent_text_errors({path: (ROOT / path).stat().st_size for path in files if not (ROOT / path).is_symlink()})
    for path in files:
        source = text(path)
        yield from secret_errors(path, source)
        if path.endswith(".md"):
            yield from link_errors(path, source, lambda target: (ROOT / target).exists())
        if path.startswith("Tests/KasetTests/") and path.endswith(".swift"):
            yield from shared_state_errors(path, source)
        if path.startswith("Sources/Kaset/") and path.endswith(".swift"):
            yield from shortcut_errors(path, source, documented)


def main():
    found = list(errors())
    for error in found:
        print(f"error: {error}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
