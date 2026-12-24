from pathlib import Path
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
    r"(?:,\s*(?:modifiers:\s*)?(?P<modifiers>\[[^\]]*\]|\.\w+)\s*)?\)"
)
SHORTCUT_ROLES = {".cancelAction", ".defaultAction"}
DIALOG_KEYS = {".escape", ".return"}
SECRETS = {
    "Google API key": re.compile(r"AIza[0-9A-Za-z_-]{35}"),
    "Google OAuth token": re.compile(r"ya29\.[0-9A-Za-z_-]{20,}"),
    "Google session cookie": re.compile(r"g\.a000[0-9A-Za-z_-]{20,}"),
    "SAPISID cookie": re.compile(r"SAPISID[\"'\s:=,]+[0-9A-Za-z_-]{16}/[0-9A-Za-z_-]{17}\b"),
    "SAPISIDHASH proof": re.compile(r"SAPISIDHASH\s+1[6-9]\d{8}_[0-9a-f]{40}\b"),
}


def dependency_errors(manifest):
    for url in re.findall(r"\.package\(\s*(?:name:\s*\"[^\"]*\",\s*)?(?:url|path|id):\s*\"([^\"]+)\"", manifest):
        if url.removesuffix(".git") not in ALLOWED_DEPENDENCIES:
            yield f"Package.swift: new dependency {url}; get the maintainer's approval, then add it to ALLOWED_DEPENDENCIES"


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
    for path in files:
        source = text(path)
        yield from secret_errors(path, source)
        if path.startswith("Sources/Kaset/") and path.endswith(".swift"):
            yield from shortcut_errors(path, source, documented)


def main():
    found = list(errors())
    for error in found:
        print(f"error: {error}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
