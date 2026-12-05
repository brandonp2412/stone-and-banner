# Mobile dice and harvest profiling — 2026-12-03

## Reproduce

Build the Flutter **profile** target `tool/profile_mobile_roll.dart` using an
isolated Android application ID or an emulator without a player's live data.
The harness generates a deterministic four-seat match and publishes the
actual reducer result for a roll of eight (two brick, one wool). It does not
exercise production autosaving or multiplayer transport. The Flutter
`FrameTiming` callback records build, raster, total span and vsync gaps
separately for the dice and harvest phases. `ROLL_TRIALS` defaults to seven.
Interrupted trials are excluded; do not touch the device during a trace.

## Findings

- S25 (Vulkan Impeller): one uninterrupted trial; 102 dice frames and 242
  harvest frames at approximately 8.33 ms vsync cadence. No observed missed
  intervals. Other trials were interrupted by foreground loss.
- Android emulator (60 Hz, SwiftShader, landscape): original first-roll
  worst vsync gap 183.33 ms; first harvest worst gap 50 ms. Subsequent
  original rolls had no gap exceeding 1.5 refresh intervals.
- Android emulator (60 Hz, SwiftShader, portrait): original first-roll
  worst vsync gap 166.67 ms. Warm trials sometimes missed intervals.
- GPU-backed emulator (host RTX 4090): no first-roll missed interval in
  either tested build. Host timing varied; one optimized warm trial missed
  an interval. Do not generalize emulator timings to the S25.

## Experiments rejected

1. Pre-rasterized dice bodies and paint-only motion: landscape median of warm
   trial p95 total span improved from 12.395 ms to 10.831 ms, but cold raster
   stalls persisted and GPU-backed comparison did not reproduce an improvement.
2. Retained dice-body and pip layers: portrait warm timing did not improve.
3. Separate static production-number artwork and animated ring: no consistent
   reduction in dice stalls; would also change the original token pulse.

All three variants were reverted. Keep the existing dice visual design.

## Verified change

A seven (or a result for which the only matching tile is blocked) has no
visible production token. The original controller nevertheless animated
an empty layer for 1550 ms. Start the number pulse only if at least one
unblocked matching tile exists. The regression test observes the production
layer's asymmetric paint count after the dice have settled. It fails with
the original controller (two additional empty paints) and passes with the fix.

This is not a verified fix for the reported S25 resource-gain/roll jitter.
An uninterrupted physical-device recording of the affected match, ideally
with its real event and autosave path, remains necessary.

## Galaxy S25 follow-up — 2026-12-05

Ran a matched 60-move hot-seat sequence on the S25 in portrait at 120 Hz
with Flutter 3.50.1 profile mode and Vulkan Impeller. The isolated Android
package used the live app controller, native preferences and normal autosaves.
The sequence used seed 85 and included 14 dice rolls, four Bandit moves,
construction, guards, turns and trades. The harness tapped the Roll and
handoff controls and dispatched other moves through the live controller.

After some rolls and Bandit moves, entering the actions phase introduced a
gameplay hint while the board was animating. Perfetto traced the full-screen
opacity pass to Impeller's offscreen rendering. A 120 Hz Android surface
request still reproduced the same stalls. Drawing the dimming and outline
with animated alpha and sliding the hint card removed the large opacity pass.
For move 35, Perfetto recorded 14 save-layer calls and a 28.92 ms peak raster
frame in the first 100 ms. The updated run recorded zero save-layer calls and
a 9.41 ms peak in the same window.

| Flutter frame timings | Baseline | Updated |
| --- | ---: | ---: |
| Dice flight gaps over 12.5 ms | 15 | 6 |
| Dice flight gaps over 20 ms | 10 | 0 |
| Longest dice flight gap | 25.01 ms | 16.73 ms |
| Peak dice flight raster time | 28.90 ms | 10.46 ms |
| Bandit onset gaps over 12.5 ms | 6 | 0 |
| Peak Bandit onset raster time | 27.43 ms | 9.66 ms |

Dice flight covers the first 552.5 ms from the first observed Flutter frame.
Bandit onset covers 300 ms. The gap comparisons exclude idle intervals of
100 ms or longer. The remaining dice flight gaps were about two 120 Hz refresh
intervals. Harvest onset still had one such gap in each run.

A discard countdown could also rebuild the board during a rolling seven.
The countdown now updates its label independently, including on the minimized
discard button. The incoming bot offer timer updates its internal value without
requesting a rebuild. Regression tests cover the discard tick during dice flight
and the bounds of opacity used during hint entry.

The Android animation sweep also exercised the native bot autosave path and
eight rolls over a loopback LAN room. It still showed isolated stalls during
cold construction and match-end transitions.

The local city-loss overlay also used a full-screen opacity pass. The tint
now fades directly and the card scales away. Across six repetitions, the
median trial's peak raster time fell from 23.42 ms to 11.36 ms. Gaps over 25 ms
fell from four to zero. The viewport tests cover portrait and landscape
layout during the animation and verify that the card has no opacity ancestor.
