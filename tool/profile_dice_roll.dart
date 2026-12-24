// Replays the dice roll that stuttered on an idle Galaxy S25 display.
// Run it through tool/profile_dice_roll.py, which supplies the saved match,
// uses a separate application ID and checks the numbers.
//
// A bot rolls after its normal pause over a still board, through the live app
// controller. Trials alternate between the original behaviour and the fix, so
// each run also proves that the device still reproduces the stutter.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart' as app;
import 'package:stone_and_banner/ui/display_rate.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';
import 'package:stone_and_banner/ui/text_cache.dart';

const _pairs = int.fromEnvironment('ROLL_PAIRS', defaultValue: 5);
final _appKey = GlobalKey();
final _frames = <ui.FrameTiming>[];

Future<void> _delay(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('gameplay_hints_enabled', false);
  await loadResourceIconPack(resourceIconStyle.value);
  runApp(app.StoneBannerApp(key: _appKey, randomizeTurnOrder: false));
  prewarmFallbackGlyphs();
  SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
  await _delay(2500);
  try {
    final replay = utf8.decode(
      base64Decode(const String.fromEnvironment('ROLL_REPLAY')),
    );
    final before = MatchEngine.importReplay(replay);
    for (var trial = 0; trial < _pairs; trial++) {
      await _trial(before, held: false);
      await _trial(before, held: true);
    }
  } on Object catch (error) {
    debugPrint('DICE_FAILED $error');
  }
  debugPrint('DICE_COMPLETE');
}

Future<void> _trial(MatchState before, {required bool held}) async {
  final dynamic controller = _appKey.currentState;
  controller.ai.pause();
  controller.setState(() => controller.page = app.Page.home);
  await WidgetsBinding.instance.endOfFrame;
  // ignore: invalid_use_of_visible_for_testing_member
  DisplayRate.enabled = held;
  controller.setState(() {
    controller
      ..match = before
      ..aiSeats = {1, 2, 3}
      ..page = app.Page.board
      ..handoff = false;
  });
  await _delay(500);
  _frames.clear();
  controller.ai.resume();
  while ((controller.match as MatchState).rollCount == before.rollCount) {
    await _delay(2);
  }
  final start = dev.Timeline.now;
  await _delay(850);
  controller.ai.pause();
  // Flutter reports timings in batches.
  await _delay(300);
  int vsync(ui.FrameTiming f) =>
      f.timestampInMicroseconds(ui.FramePhase.vsyncStart);
  // The first 550 ms are the flight; after that the dice are still.
  final flight = _frames
      .where((f) => vsync(f) >= start - 45000 && vsync(f) < start + 550000)
      .toList();
  double worst(Iterable<int> values) =>
      values.fold(0, (a, b) => a > b ? a : b) / 1000;
  final gaps = [
    for (var i = 1; i < flight.length; i++)
      vsync(flight[i]) - vsync(flight[i - 1]),
  ];
  debugPrint(
    'DICE_TRIAL ${jsonEncode({'held': held, 'hz': ui.PlatformDispatcher.instance.views.first.display.refreshRate, 'frames': flight.length, 'slow_gaps': gaps.where((gap) => gap > 20000).length, 'worst_gap_ms': worst(gaps), 'worst_build_ms': worst(flight.map((f) => f.buildDuration.inMicroseconds)), 'worst_raster_ms': worst(flight.map((f) => f.rasterDuration.inMicroseconds))})}',
  );
}
