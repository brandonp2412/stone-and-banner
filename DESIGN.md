---
name: Stone & Banner
description: Illustrated medieval tabletop strategy with restrained, legible controls.
colors:
  dark-surface: "#182a31"
  dark-raised: "#20343c"
  dark-ink: "#dce8e9"
  dark-muted: "#adc4c6"
  dark-outline: "#40565b"
  gold: "#e5c183"
  innovation: "#8ebdff"
  commerce: "#6de0ae"
  light-surface: "#fffaf2"
  light-raised: "#eee9df"
  light-ink: "#24383d"
  light-muted: "#405458"
  light-outline: "#69736f"
  light-gold: "#684411"
  light-innovation: "#285c8e"
  light-commerce: "#125741"
typography:
  headline:
    fontFamily: NotoSans
    fontSize: "19px"
    fontWeight: 700
  title:
    fontFamily: NotoSans
    fontSize: "16px"
    fontWeight: 800
  body:
    fontFamily: NotoSans
    fontSize: "12px"
    lineHeight: 1.3
  label:
    fontFamily: NotoSans
    fontSize: "12px"
    fontWeight: 600
rounded:
  control: "8px"
  build-action: "10px"
  realm-panel: "12px"
spacing:
  compact: "4px"
  gap: "8px"
  group: "12px"
components:
  build-action:
    backgroundColor: "{colors.dark-raised}"
    textColor: "{colors.dark-ink}"
    rounded: "{rounded.build-action}"
    padding: "10px 12px"
    height: "52px"
  realm-panel:
    backgroundColor: "{colors.dark-surface}"
    rounded: "{rounded.realm-panel}"
  realm-innovation-available:
    backgroundColor: "{colors.innovation}"
    textColor: "{colors.dark-surface}"
    rounded: "{rounded.control}"
    height: "40px"
---

# Design System: Stone & Banner

## Overview
**Creative North Star: "The illustrated tabletop"** (inferred from existing UI).
Illustrated terrain leads; compact slate controls support play. Light mode uses parchment surfaces without recoloring art.

## Colors
Use `gameColor` in `lib/ui/game_colors.dart`. Map ink and surfaces together. Gold marks general actions; blue, green and gold identify Realm tracks.

## Typography
Bundled Noto Sans. Bold headings, concise sentence-case labels. Honor system text scaling; sizes above are Flutter logical pixels.

## Layout
Below 900dp, actions use full-screen pages; wider layouts retain a sidebar. Realm stacks unless panel width ≥720 × text scale. Preserve resource tray access.

## Elevation & Depth
Tonal surfaces, restrained outlines, game art. Animate gameplay changes, not decoration.

## Shapes
Modest 8–12dp radii. Hex tiles and circular tier markers define the game geometry.

## Components
Costs use `CostChips`: one chip per good, coral with have/need (1/3) when short. Build: outlined icon and cost chips, gold selection, and a short note when the board blocks an affordable action. Realm: illustrated headers, inline tier benefits. Available upgrades get a branch-accent button; blocked ones state the reason and show no button. Match action buttons are 44dp with 10dp corners. Goods the player has none of fade in the tray. Keep persistent resource counts, active tab indication and compact Material dialogs.

## Do's and Don'ts
- Do reuse existing art and theme mappings.
- Do inspect light/dark, portrait, landscape and desktop screenshots.
- Don't obscure board actions or substitute decorative cards for information.
