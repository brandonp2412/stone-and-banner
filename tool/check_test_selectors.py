#!/usr/bin/env python3
"""Reject UI interaction locators tied to wording, widget types or ordering."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INTERACTION = re.compile(
    r"\b(?:tester|t)\.(?:tap|longPress|enterText|drag|ensureVisible|"
    r"scrollUntilVisible|fling|showKeyboard|startGesture)\s*\("
)
FRAGILE = re.compile(
    r"\bfind\.(?:text(?:Containing)?|byType|byTooltip|byIcon|"
    r"widgetWithText|byWidgetPredicate|bySemanticsLabel)\s*\("
    r"|\bresourceLabel\s*\(|\.(?:first|last)\b|\.at\s*\("
)
ALIAS = re.compile(r"\b(?:final|var|Finder)\s+(\w+)\s*=\s*([^;]+);")
EXCEPTION = re.compile(r"// test-id-exception: \S.+")
errors = []


def arguments(source, start):
    """Return a balanced call body, ignoring delimiters inside strings."""
    depth = 1
    quote = None
    escape = False
    for index in range(start, len(source)):
        char = source[index]
        if quote:
            if escape:
                escape = False
            elif char == "\\":
                escape = True
            elif char == quote:
                quote = None
        elif char in ("'", '"'):
            quote = char
        elif char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return source[start:index]
    return source[start:]


def allowed(source, offset):
    line = source.count("\n", 0, offset)
    return any(EXCEPTION.search(row) for row in source.splitlines()[max(0, line - 1):line + 1])


def report(path, source, offset, message):
    if not allowed(source, offset):
        errors.append(f"{path.relative_to(ROOT)}:{source.count(chr(10), 0, offset) + 1}: {message}")


for path in sorted((ROOT / "test").rglob("*.dart")):
    source = path.read_text()
    aliases = {}
    cursor = 0
    for match in INTERACTION.finditer(source):
        for alias in ALIAS.finditer(source, cursor, match.start()):
            aliases[alias[1]] = alias[2]
        cursor = match.start()
        body = arguments(source, match.end())
        # Scrollable is a framework implementation detail. A descendant of an
        # explicitly identified list is safe; selecting one by index is not.
        body = re.sub(r"matching:\s*find\.byType\(Scrollable\)", "", body)
        first = body.strip().split(",", 1)[0].strip()
        alias = aliases.get(first, "")
        # Coordinate/domain computations are not finder ordering.
        alias = alias if "find." in alias or "resourceLabel(" in alias else ""
        if FRAGILE.search(body) or FRAGILE.search(alias):
            report(path, source, match.start(), "Use a stable test ID for interactions")


for path in [ROOT / "tool/browser_smoke.dart", ROOT / "tool/capture_readme_screenshots.dart"]:
    source = path.read_text()
    for match in re.finditer(
        r"\.(?:get_by_text|get_by_role|get_by_label|get_by_placeholder|get_by_title|findElement|findElements)\s*\(",
        source,
    ):
        report(path, source, match.start(), "Use browser_harness.dart stable ID helpers")


if errors:
    print("\n".join(errors))
    raise SystemExit(1)
print("Stable interaction locator check passed.")
