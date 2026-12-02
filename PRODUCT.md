# Product

<!-- impeccable:product-schema 1 -->

## Platform

android

The same Flutter Material 3 interface also ships on web, Linux and Windows. Preserve responsive desktop, phone portrait and phone landscape layouts.

## Users

Players of turn-based strategy board games, playing alone against bots, sharing a device or playing with friends. Audience description inferred from the implemented modes; no additional demographic assumptions.

## Product Purpose

Build, trade and defend a realm. Reach 15 Renown through strategic decisions.

## Operating Context

Players manage resources, place roads and buildings on a hex map, develop towns, recruit guards, trade and respond to raids. Sessions can span multiple turns and be resumed from autosaves. Preserve the board as the primary play surface.

## Capabilities and Constraints

- Offline bot matches, pass-and-play, LAN and peer-to-peer multiplayer.
- Build, Trade, Cards and Realm are match action categories. Innovation, Commerce and Governance are the three Realm development tracks.
- Previewing a tier must never spend goods or dispatch a game event.
- Preserve legal action checks, private opponent hands, automatic saves, replay compatibility and stable interaction identifiers.
- Use the existing Flutter engine and local-first architecture; do not introduce paid infrastructure for design work.

## Brand Commitments

Stone & Banner is the product name. Use its existing tabletop illustrations, stone-and-gold-banner crest, resource icons and game terminology. Keep interface copy concise and specific.

## Evidence on Hand

See README.md, lib/engine/, lib/ui/rules_reference.dart, assets/art/, test/goldens/ and fastlane/metadata/android/en-US/images/.

## Product Principles

- Make the next legal action, cost and benefit legible.
- Keep the board and player state accessible; avoid covering either without a gameplay reason.
- Give useful feedback when actions are unavailable.
- Preserve feature parity across supported layouts, including off-turn browsing.

## Accessibility & Inclusion

Support light and dark themes, system text scaling, keyboard navigation and touch. Use meaningful semantic identifiers and labels; test compact landscape as well as portrait and desktop.
