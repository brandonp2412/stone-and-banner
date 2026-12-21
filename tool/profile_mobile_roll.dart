// Deterministic real-engine roll benchmark. Run on an isolated Android app.
// flutter run --profile -d <device> -t tool/profile_mobile_roll.dart
// Do not install this target over a real player's application ID.
// Times describe the MatchView animations, not the full app's autosave path.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Use an isolated preference store, never a live player's preferences.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await loadResourceIconPack(resourceIconStyle.value);
  await loadTabletopArt();
  runApp(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
      home: const _RollScenario(),
    ),
  );
}

class _RollScenario extends StatefulWidget {
  const _RollScenario();
  @override
  State<_RollScenario> createState() => _RollScenarioState();
}

class _RollScenarioState extends State<_RollScenario>
    with WidgetsBindingObserver {
  late final MatchState initial;
  late final MatchState rolled;
  late MatchState state;
  final frames = <ui.FrameTiming>[];
  late final TimingsCallback recordFrames = frames.addAll;
  bool _interrupted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    var base = MatchEngine.newGame(['Ada', 'Ben', 'Cora', 'Dee'], 804);
    for (var i = 0; i < 8; i++) {
      base = MatchEngine.apply(
        base,
        PlaceVillage(MatchEngine.legalVertices(base).first),
      );
      base = MatchEngine.apply(
        base,
        PlaceRoad(MatchEngine.legalEdges(base).first),
      );
    }
    for (var i = 0; i < 1000; i++) {
      final candidate = base.copyWith(phase: MatchPhase.roll, rollCount: i);
      final dice = MatchEngine.expectedDice(candidate);
      if (dice.$1 + dice.$2 == 7) continue;
      final result = MatchEngine.apply(candidate, RollDice(dice.$1, dice.$2));
      final gains = Resource.values
          .where(
            (r) =>
                (result.current.stores[r] ?? 0) >
                (candidate.current.stores[r] ?? 0),
          )
          .length;
      if (gains >= 2 || (i >= 100 && gains > 0)) {
        initial = candidate;
        rolled = result;
        break;
      }
    }
    state = initial;
    SchedulerBinding.instance.addTimingsCallback(recordFrames);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(runScenario()),
    );
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(recordFrames);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _interrupted = true;
  }

  Future<void> runScenario() async {
    await Future<void>.delayed(const Duration(seconds: 4));
    if (!mounted) return;
    final display = View.of(context).display;
    final refreshRate = display.refreshRate;
    debugPrint(
      'ROLL_SETUP ${jsonEncode({
        'hz': refreshRate,
        'width': MediaQuery.sizeOf(context).width,
        'height': MediaQuery.sizeOf(context).height,
        'dice': rolled.dice,
        'gains': {for (final r in Resource.values) r.name: (rolled.current.stores[r] ?? 0) - (initial.current.stores[r] ?? 0)},
      })}',
    );
    const trials = int.fromEnvironment('ROLL_TRIALS', defaultValue: 7);
    for (var trial = 0; trial < trials; trial++) {
      if (!mounted) return;
      setState(() => state = initial);
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (!mounted) return;
      frames.clear();
      _interrupted =
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
      setState(() => state = rolled);
      await Future<void>.delayed(const Duration(milliseconds: 3900));
      if (!mounted) return;
      if (_interrupted || frames.isEmpty) {
        debugPrint('ROLL_INTERRUPTED $trial');
        continue;
      }
      final start = frames.first.timestampInMicroseconds(
        ui.FramePhase.vsyncStart,
      );
      final active = frames.where((f) {
        final elapsed =
            f.timestampInMicroseconds(ui.FramePhase.vsyncStart) - start;
        return elapsed >= 0 && elapsed < 2900000;
      }).toList();
      final dice = active
          .where(
            (f) =>
                f.timestampInMicroseconds(ui.FramePhase.vsyncStart) - start <
                850000,
          )
          .toList();
      final harvest = active
          .where(
            (f) =>
                f.timestampInMicroseconds(ui.FramePhase.vsyncStart) - start >=
                850000,
          )
          .toList();
      report(trial, 'dice', dice, refreshRate);
      report(trial, 'harvest', harvest, refreshRate);
    }
    debugPrint('ROLL_PROFILE_COMPLETE');
  }

  void report(
    int trial,
    String phase,
    List<ui.FrameTiming> sample,
    double refreshRate,
  ) {
    final intervals = [
      for (var i = 1; i < sample.length; i++)
        sample[i].timestampInMicroseconds(ui.FramePhase.vsyncStart) -
            sample[i - 1].timestampInMicroseconds(ui.FramePhase.vsyncStart),
    ]..sort();
    final budget = intervals.length >= 5
        ? intervals[intervals.length ~/ 5].toDouble()
        : 1000000 / refreshRate;
    Map<String, num> stats(List<int> values) {
      values.sort();
      if (values.isEmpty) return {};
      return {
        'p50_ms': values[(values.length - 1) ~/ 2] / 1000,
        'p95_ms': values[((values.length - 1) * .95).round()] / 1000,
        'max_ms': values.last / 1000,
        'over_budget': values.where((v) => v > budget + 100).length,
      };
    }

    final gaps = [
      for (var i = 1; i < sample.length; i++)
        sample[i].timestampInMicroseconds(ui.FramePhase.vsyncStart) -
            sample[i - 1].timestampInMicroseconds(ui.FramePhase.vsyncStart),
    ];
    debugPrint(
      'ROLL_PROFILE ${jsonEncode({'trial': trial, 'phase': phase, 'frames': sample.length, 'budget_ms': budget / 1000, 'build': stats(sample.map((f) => f.buildDuration.inMicroseconds).toList()), 'raster': stats(sample.map((f) => f.rasterDuration.inMicroseconds).toList()), 'total': stats(sample.map((f) => f.totalSpan.inMicroseconds).toList()), 'vsync_gap': stats(gaps), 'missed_intervals': gaps.where((g) => g > budget * 1.5).length})}',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: MatchView(state: state, visibleSeat: state.active, onEvent: (_) {}),
  );
}
