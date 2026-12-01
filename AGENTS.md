

# Release notes
- Before publishing, inspect changes since the last published release, including the diff, not just commit titles. Write concise plain-English notes about actual user-visible changes.
- Commit the notes as release-notes/<version>.txt (without a v prefix), using at most 500 characters. Write one Markdown bullet per line, each starting with `- `; no paragraph or heading. Never use raw commit subjects, unverified claims, or generic placeholder text. Prepare notes before triggering the release workflow.
- The release workflow uses the same notes for supported release destinations. Do not publish an extra release solely because release automation changed. Do not rewrite historical releases.
- Commit notes before creating a version tag. Rebuilding an already-published tag preserves its release body.


# Stable test IDs
- Give interactive Flutter controls a descriptive `ValueKey<String>` and web controls the corresponding `Semantics(identifier: ...)`. Reuse the same ID across mutually exclusive responsive layouts. IDs must be unique among concurrently visible controls.
- Use domain IDs for dynamic objects (seat, resource enum name, card definition, offer ID, vertex, edge and tile). Never derive IDs from translated or displayed text. When identical cards occur, include an instance discriminator.
- Use `find.byKey` in widget tests and the shared `tool/browser_harness.dart` helper in browser smoke tests. Do not select interactive controls by text, tooltip, widget type, CSS class, or finder position. Scope scrollables to a keyed container. For genuine pointer tests, resolve the board target from the domain ID and use its actual position.
- Assert wording, geometry, accessibility labels, or widget properties only when that property is what the test is meant to verify. A deliberate interaction exception must carry a narrow `// test-id-exception: reason` comment on the preceding line (or same line); do not use exceptions for missing keys. Run `python3 tool/check_test_selectors.dart` locally; main CI enforces it.
- Wait for meaningful state, not fixed delays. Where an animation is the subject of a test, explicit animation time is appropriate.
