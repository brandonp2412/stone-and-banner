// Finds dice jitter in a real match against bots, on a real device.
//
// Every roll is made by the live app controller, with its autosave and bot
// isolates. Each roll logs a ROLL line naming the event index, so a bad one can
// be replayed. Always build with the benchmark application ID:
//   flutter build apk --profile --split-per-abi --target-platform android-arm64 \
//     --android-project-arg=benchmarkId=true -t tool/profile_dice_match.dart
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/ai.dart';
import 'package:stone_and_banner/engine/heuristic_ai.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/main.dart' as app;
import 'package:stone_and_banner/ui/resource_icon.dart';
import 'package:stone_and_banner/ui/text_cache.dart';

const _seed = int.fromEnvironment('ROLL_SEED', defaultValue: 85);
const _rolls = int.fromEnvironment('ROLL_LIMIT', defaultValue: 60);
const _skipBots = bool.fromEnvironment('ROLL_SKIP_BOTS');

final _appKey = GlobalKey();
final _frames = <ui.FrameTiming>[];
var _pointer = 0;

MatchEvent? _choose(MatchState state) =>
    const HeuristicAi(trades: false).choose(state);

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
  unawaited(_play());
}

bool _tap(String id) {
  RenderBox? box;
  void visit(Element element) {
    if (element.widget.key == ValueKey<String>(id)) {
      box = element.renderObject! as RenderBox;
    }
    element.visitChildren(visit);
  }

  (_appKey.currentContext! as Element).visitChildren(visit);
  final target = box;
  if (target == null) return false;
  final at = target.localToGlobal(target.size.center(Offset.zero));
  final pointer = ++_pointer;
  GestureBinding.instance
    ..handlePointerEvent(PointerDownEvent(pointer: pointer, position: at))
    ..handlePointerEvent(PointerUpEvent(pointer: pointer, position: at));
  return true;
}

Future<void> _play() async {
  await _delay(3000);
  final dynamic controller = _appKey.currentState;
  final view = ui.PlatformDispatcher.instance.views.first;
  debugPrint('SETUP hz=${view.display.refreshRate} size=${view.physicalSize}');
  controller.setState(() {
    controller.match = MatchEngine.newGame(
      ['Ada', 'Ben', 'Cora', 'Dee'],
      _seed,
      cardDeckVersion: 4,
    );
    controller.aiSeats = {1, 2, 3};
    controller.autoSkipBots = _skipBots;
    controller.page = app.Page.board;
    controller.handoff = false;
  });

  var seen = 0;
  SchedulerBinding.instance.addPersistentFrameCallback((_) {
    final match = controller.match as MatchState?;
    if (match == null || match.rollCount == seen) return;
    seen = match.rollCount;
    unawaited(_report(match, controller.aiSeats.contains(match.active)));
  });

  while (seen < _rolls) {
    final state = controller.match as MatchState;
    if (state.phase == MatchPhase.finished) break;
    if (controller.aiActing as bool) {
      await _delay(50);
      continue;
    }
    final choice = await compute(_choose, state);
    if (choice == null) throw StateError('No move at ${state.events.length}');
    final move = AiActionAdapter.settleTradeResponse(state, choice);
    await _delay(500);
    if (!identical(controller.match, state)) continue;
    if (move is! RollDice || !_tap('turn-roll')) controller.dispatch(move);
    await _delay(move is RollDice ? 1700 : 300);
  }
  await _delay(3000);
  debugPrint('COMPLETE');
}

Future<void> _report(MatchState match, bool bot) async {
  final start = dev.Timeline.now;
  dev.Timeline.instantSync('ROLL', arguments: {'event': match.events.length});
  await _delay(2600);
  int at(ui.FrameTiming f, ui.FramePhase phase) =>
      f.timestampInMicroseconds(phase);
  final sample = _frames.where((f) {
    final vsync = at(f, ui.FramePhase.vsyncStart);
    return vsync > start - 40000 && vsync < start + 850000;
  }).toList();
  final slow = [
    for (var i = 0; i < sample.length; i++)
      if (sample[i].buildDuration.inMicroseconds > 6000 ||
          sample[i].rasterDuration.inMicroseconds > 7000 ||
          i > 0 &&
              at(sample[i], ui.FramePhase.vsyncStart) -
                      at(sample[i - 1], ui.FramePhase.vsyncStart) >
                  12500)
        [
          (at(sample[i], ui.FramePhase.vsyncStart) - start) / 1000,
          i == 0
              ? 0
              : (at(sample[i], ui.FramePhase.vsyncStart) -
                        at(sample[i - 1], ui.FramePhase.vsyncStart)) /
                    1000,
          sample[i].buildDuration.inMicroseconds / 1000,
          sample[i].rasterDuration.inMicroseconds / 1000,
        ],
  ];
  debugPrint(
    'ROLL ${jsonEncode({'event': match.events.length, 'n': match.rollCount, 'bot': bot, 'dice': match.dice, 'phase': match.phase.name, 'frames': sample.length, 'slow_at_gap_build_raster': slow})}',
  );
  if (slow.any((f) => f[1] > 20)) {
    // Enough to replay this exact roll.
    final replay = jsonDecode(MatchEngine.exportReplay(match)) as Map;
    debugPrint('REPLAY_HEAD ${jsonEncode({...replay, 'events': <Object>[]})}');
    debugPrint('REPLAY_EVENTS ${jsonEncode(replay['events'])}');
  }
  _frames.removeWhere((f) => at(f, ui.FramePhase.vsyncStart) < start);
}
