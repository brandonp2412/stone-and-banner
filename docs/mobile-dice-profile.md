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
