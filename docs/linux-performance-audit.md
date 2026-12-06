# Linux performance audit — 2026-12-03

## Reproduction

Run on Glass in native profile mode:

```sh
python3 tool/profile_linux.py /tmp/sab-audit-new --target lan
python3 tool/profile_linux.py /tmp/sab-history-new --target history
python3 tool/profile_linux.py /tmp/sab-webrtc-new --target webrtc
python3 tool/profile_linux.py /tmp/sab-visibility-new --target visibility
```

Omit the target for the full existing presentation fixture suite. Each run
requires a fresh output directory and captures timestamp-bounded VM timeline,
CPU samples and frame statistics, including the 16.67 and 8.33 ms budgets.
The collector acknowledges each capture before the next trial, avoiding
timeline serialization during the next animation. The native GTK test title
contains the Glass dwl hidden sentinel; normal application titles are unchanged.
Render-tree PNGs can be inspected without restoring the hidden window.
Hidden and visible runs may have different viewport sizes and scheduling,
so do not directly compare them as controlled A/B trials.

## Findings

- The previous 37-scenario run is at /tmp/sab-full-audit. Its LAN-after
  run recorded 18/1131 total spans over 16.67 ms, with a 47.365 ms maximum.
- /tmp/sab-full-audit-v3 contains 20 live LAN trials with per-trial timelines
  and CPU profiles. This exploratory run recorded 18/1148 overruns and
  a 39.841 ms maximum. A speculative desktop text measurement cache was
  subsequently discarded because an independent A/B did not establish a benefit.
- CPU profiles identified repeated private replay serialization in room view
  construction. The new path constructs a fresh map directly and does not
  visit the entire replay. Redaction and JSON wire shape remain tested.
- /tmp/sab-full-audit-history: alternating four-seat snapshot-construction
  trials with 2,016 synthetic events. Legacy durations (ms): 17.953,
  5.906, 19.657, 5.686. Direct: 0.053, 0.057, 0.077, 0.073.
  Median 11.9295 -> 0.065 ms (99.46% reduction); legacy 5/358 total
  spans over 16.67 ms, direct 0/360. This isolates snapshot construction,
  not the full network transport. Actual app autosave on the synthetic
  history with mocked preferences: two frames, maximum 9.904 ms.
- /tmp/sab-hidden-visibility: 94 rendered frames, maximum 27.345 ms,
  2/94 >16.67 ms, 19/94 >8.33 ms. Inspected render-tree screenshot.
- /tmp/sab-hidden-webrtc: real native host/guest data-channel roll committed;
  96 rendered frames, 2 >16.67 ms, 69 >8.33 ms, maximum 22.311 ms.
  Inspected render-tree screenshot. This is a same-host transport test,
  not a remote WAN/relay benchmark.

## Coverage and outstanding work

- Existing presentation fixtures exercise board entrance, construction, guard
  effects, crown road, production, robbery, raid, destruction, card acquisition
  and use, trade, bot handoff, victory and defeat.
- Real transports: LAN (20 trials), WebRTC (one guest roll); broader WebRTC
  action and remote-network coverage remains outstanding.
- Autosave: long synthetic history with mock storage; real disk I/O and
  lengthy authentic match history remain unmeasured.
- Menu navigation, lobby feedback, focus hints, card illustration, trade
  resource transfer, scrolling/hover, rapid overlapping interactions,
  late-game dense boards and portrait/landscape viewport matrix require
  further dedicated profiling.
- Remaining UI layout and raster outliers are not proven unavoidable.
  60 Hz completion criterion is unmet; 120 Hz numbers are budget checks
  from these runs, not an actual 120 Hz display certification.

Do not interpret this partial audit as exhaustive coverage or a zero-jitter
certification. Raw captures and synthetic screenshots stay outside Git.

# Jitter pass — 2026-12-06

Full suite (`python3 tool/profile_linux.py <dir>`), counting frames where the
UI or raster thread exceeded the budget, as DevTools does:

| | before | after |
|---|---|---|
| frames over 16.67 ms | 4 | 0 |
| frames over 8.33 ms | 66 | 10 |
| worst UI frame | 27.5 ms | 10.5 ms |
| worst raster frame | 13.0 ms | 9.3 ms |

Causes and fixes:

- Linux Material typography adds five named fallback families (Ubuntu,
  Cantarell, …) to every text style. fontconfig resolved them for each new
  weight, 7–9 ms the first time. The app themes now clear the list; NotoSans
  is bundled.
- First use of the colour emoji font took ~4 ms of layout and ~7 ms of glyph
  atlas raster. `prewarmFallbackGlyphs` (lib/ui/text_cache.dart) warms each
  family list and weight between frames after startup and pre-rasterizes the
  board burst glyphs. A test keeps its glyph list in step with lib/.
- Board painters laid out text on every animation frame. Labels, burst glyphs
  and destruction banners now reuse their layouts.
- Any match change rebuilt all eight build buttons. Each is now keyed on what
  it shows. Gaining or spending the last card remounted the whole action panel
  through a `TabBarView` key; pages are keyed by tab instead.
- Each hot-seat handoff remounted `MatchView` when the player pressed ready.
  The next board is built offstage and suspended one frame after the handoff
  screen appears, so the reveal costs nothing.

Use `--layout-detail` for per-render-object attribution; it now enables the
endless trace buffer so the first frame of each trial is kept.

Remaining: in the `playthrough` target, mount and layout of large state
changes still reach 10–16 ms on some turns, and text under animated
`Transform.scale` re-rasterizes glyphs each frame (raster, within budget).
A comparison run of the playthrough was disturbed by another GPU workload
and should be repeated on an idle machine.
