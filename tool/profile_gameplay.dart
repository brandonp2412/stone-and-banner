// Run on a real Flutter engine: flutter run -d linux --profile -t tool/profile_gameplay.dart
// The isolated deterministic match emits JSON frame timings for pointer hover
// and synthetic inventory gains. It never loads or writes a player's save.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The benchmark must never read or write a real player's preferences.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
  await loadResourceIconPack(resourceIconStyle.value);
  await loadTabletopArt();
  runApp(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
      home: const _Scenario(),
    ),
  );
}

class _Scenario extends StatefulWidget {
  const _Scenario();
  @override
  State<_Scenario> createState() => _ScenarioState();
}

class _ScenarioState extends State<_Scenario> {
  late MatchState state;
  final timings = <ui.FrameTiming>[];

  @override
  void initState() {
    super.initState();
    state = MatchEngine.newGame(['Ada', 'Ben', 'Cora', 'Dee'], 804);
    for (var i = 0; i < 8; i++) {
      state = MatchEngine.apply(
        state,
        PlaceVillage(MatchEngine.legalVertices(state).first),
      );
      state = MatchEngine.apply(
        state,
        PlaceRoad(MatchEngine.legalEdges(state).first),
      );
    }
    final bank = Map<Resource, int>.of(state.bank);
    final stores = Map<Resource, int>.of(state.current.stores);
    for (final good in Resource.values) {
      bank[good] = bank[good]! - 3;
      stores[good] = (stores[good] ?? 0) + 3;
    }
    final players = state.players.toList();
    players[state.active] = state.current.copyWith(stores: stores);
    state = state.copyWith(
      phase: MatchPhase.actions,
      players: players,
      bank: bank,
    );
    SchedulerBinding.instance.addTimingsCallback(timings.addAll);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(runScenario()),
    );
  }

  Future<void> runScenario() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    timings.clear();
    if (!mounted) return;
    final size = MediaQuery.sizeOf(context);
    for (var i = 0; i < 240; i++) {
      GestureBinding.instance.handlePointerEvent(
        PointerHoverEvent(
          position: Offset(
            size.width * (.34 + .19 * math.sin(i * .06)),
            size.height * (.5 + .3 * math.cos(i * .09)),
          ),
          kind: ui.PointerDeviceKind.mouse,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    report('hover');
    timings.clear();
    for (var i = 0; i < 6; i++) {
      setState(() {
        final players = state.players.toList();
        final stores = Map<Resource, int>.of(state.current.stores);
        stores[Resource.wood] = (stores[Resource.wood] ?? 0) + 1;
        players[state.active] = state.current.copyWith(stores: stores);
        state = state.copyWith(
          rollCount: state.rollCount + 1,
          players: players,
          dice: 6,
        );
      });
      await Future<void>.delayed(const Duration(milliseconds: 1800));
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    report('harvest');
    debugPrint('PROFILE_COMPLETE');
  }

  void report(String scenario) {
    List<int> sorted(Duration Function(ui.FrameTiming) get) =>
        timings.map((frame) => get(frame).inMicroseconds).toList()..sort();
    Map<String, num> stats(List<int> data) => data.isEmpty
        ? {}
        : {
            'p50_ms': data[(data.length - 1) ~/ 2] / 1000,
            'p95_ms': data[((data.length - 1) * .95).round()] / 1000,
            'max_ms': data.last / 1000,
            'over_16_7ms': data.where((v) => v > 16667).length,
          };
    debugPrint(
      'PROFILE ${jsonEncode({'scenario': scenario, 'frames': timings.length, 'build': stats(sorted((f) => f.buildDuration)), 'raster': stats(sorted((f) => f.rasterDuration)), 'total': stats(sorted((f) => f.totalSpan))})}',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: MatchView(state: state, visibleSeat: state.active, onEvent: (_) {}),
  );
}
