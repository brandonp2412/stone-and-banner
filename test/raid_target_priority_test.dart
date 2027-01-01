import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/simulation.dart';
import 'package:stone_and_banner/ui/invasion_feedback.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'landscape_tabletop_test.dart' show tableWithSupplies;
import 'match_end_modal_test.dart' show setup;

MatchState raid({
  bool villagesOnlyLeader = false,
  bool tied = false,
  bool legacy = false,
}) {
  final base = tableWithSupplies();
  final sites = {
    for (final entry in base.sites.entries)
      entry.key: Site(entry.value.owner, Structure.village),
  };
  // Give the higher-numbered junction to the stronger player.
  final towns = sites.keys.toList()..sort();
  final low = towns.first;
  final high = towns.lastWhere((v) => sites[v]!.owner != sites[low]!.owner);
  final lowOwner = sites[low]!.owner;
  final highOwner = sites[high]!.owner;
  final other = List.generate(
    base.players.length,
    (i) => i,
  ).firstWhere((i) => i != lowOwner && i != highOwner);
  sites[low] = Site(lowOwner, Structure.town);
  sites[high] = Site(highOwner, Structure.town);
  return base.copyWith(
    phase: MatchPhase.invasion,
    reaverPressure: base.raidInterval,
    sites: sites,
    players: [
      for (var i = 0; i < base.players.length; i++)
        base.players[i].copyWith(
          buildings: [
            for (final site in sites.values)
              if (site.owner == i) site.structure,
          ],
          charterPoints: i == highOwner && !tied ? 2 : 0,
          guardianHonour: i == other && villagesOnlyLeader ? 2 : 0,
        ),
    ],
    crownRoadHolder: villagesOnlyLeader ? other : null,
    // Older recorded raids always hit the top-scoring owner.
    weightedRaidsFromEvent: legacy ? 1 << 30 : 0,
  );
}

List<int> eligible(MatchState state) => [
  for (final entry in state.sites.entries)
    if (entry.value.structure != Structure.village) entry.key,
]..sort();

MatchState resolve(MatchState state) =>
    MatchEngine.apply(state, const ResolveInvasion());

void main() {
  test('older raids: full current Renown outranks junction number', () {
    final before = raid(legacy: true);
    final targets = eligible(before);
    final leader = before.sites[targets.last]!.owner;
    expect(
      MatchEngine.score(before, leader),
      greaterThan(
        MatchEngine.score(before, before.sites[targets.first]!.owner),
      ),
    );
    final after = resolve(before);
    expect(after.sites[targets.last]!.structure, Structure.village);
    expect(after.sites[targets.first]!.structure, Structure.town);
    expect(after.lastInvasion, MatchEngine.invasionForecast(before));
  });

  test('older raids: tied leaders keep the lowest junction regardless of map order', () {
    final before = raid(tied: true, legacy: true);
    final targets = eligible(before);
    expect(
      MatchEngine.score(before, before.sites[targets.first]!.owner),
      MatchEngine.score(before, before.sites[targets.last]!.owner),
    );
    final after = resolve(before);
    expect(after.sites[targets.first]!.structure, Structure.village);
    expect(after.sites[targets.last]!.structure, Structure.town);
    final reordered = before.copyWith(
      sites: Map.fromEntries(before.sites.entries.toList().reversed),
    );
    expect(
      MatchEngine.snapshot(resolve(reordered)),
      MatchEngine.snapshot(after),
    );
  });

  test('village-only leader is skipped for next highest eligible player', () {
    final before = raid(villagesOnlyLeader: true, legacy: true);
    final targets = eligible(before);
    final leader = before.crownRoadHolder!;
    expect(
      before.sites.values
          .where((s) => s.owner == leader)
          .every((s) => s.structure == Structure.village),
      isTrue,
    );
    expect(
      MatchEngine.score(before, leader),
      greaterThan(MatchEngine.score(before, before.sites[targets.last]!.owner)),
    );
    final after = resolve(before);
    expect(after.sites[targets.last]!.structure, Structure.village);
    expect(after.sites[targets.first]!.structure, Structure.town);
  });

  test('a fort protects the leading building and successful defence prevents damage', () {
    final before = raid(legacy: true);
    final targets = eligible(before);
    final protected = before.copyWith(fortified: {targets.last});
    final after = resolve(protected);
    expect(after.fortified, isEmpty);
    expect(after.sites, before.sites);
    expect(
      after.players.map((p) => p.stores),
      before.players.map((p) => p.stores),
    );
    final defended = resolve(before.copyWith(invasionAid: 2));
    expect(defended.sites, before.sites);
    expect(defended.lastInvasion, startsWith('Defended'));
  });

  test('real simulated matches resolve and replay the documented policy', () {
    var attacks = 0;
    for (final seed in [17, 29, 43]) {
      final played = BalanceSimulation.run(seed: seed, maxRounds: 30).state;
      var state = MatchEngine.newGame(
        played.players.map((p) => p.id).toList(),
        played.seed,
        boardSeed: played.board.seed,
        balance: played.balance,
        cardDeckVersion: played.cardDeckVersion,
        turnOrder: played.turnOrder,
      );
      for (final event in played.events) {
        final before = state;
        state = MatchEngine.apply(state, event);
        if (event is! ResolveInvasion ||
            !state.lastInvasion.startsWith('Invasion')) {
          continue;
        }
        final odds = MatchEngine.raidOdds(before);
        if (odds.isEmpty) continue;
        attacks++;
        final hit = [
          for (final v in eligible(before))
            if (state.sites[v]!.structure != before.sites[v]!.structure ||
                (before.fortified.contains(v) && !state.fortified.contains(v)))
              v,
        ];
        // One building falls, owned by a player the forecast gave odds to,
        // and it is that owner's lowest eligible junction.
        expect(hit, hasLength(1));
        final owner = before.sites[hit.single]!.owner;
        expect(odds.keys, contains(owner));
        expect(
          hit.single,
          eligible(before).firstWhere((v) => before.sites[v]!.owner == owner),
        );
        expect(state.lastInvasion, contains(before.players[owner].id));
        if (odds.length > 1) {
          expect(MatchEngine.invasionForecast(before), contains('likelier'));
        } else {
          expect(state.lastInvasion, MatchEngine.invasionForecast(before));
        }
      }
      expect(MatchEngine.snapshot(state), MatchEngine.snapshot(played));
      expect(
        MatchEngine.snapshot(
          MatchEngine.importReplay(MatchEngine.exportReplay(played)),
        ),
        MatchEngine.snapshot(played),
      );
    }
    expect(attacks, greaterThan(0));
    debugPrint(
      'Checked $attacks failed-defence raids across 3 simulated matches.',
    );
  });

  test('failed defence hits the leader most often but not always', () {
    final before = raid();
    final targets = eligible(before);
    final leader = before.sites[targets.last]!.owner;
    final odds = MatchEngine.raidOdds(before);
    expect(
      odds.keys,
      unorderedEquals(targets.map((v) => before.sites[v]!.owner)),
    );
    expect(odds[leader], greaterThan(0.5));
    expect(odds[leader], lessThan(1));
    var leaderHits = 0;
    const draws = 400;
    for (var roll = 1; roll <= draws; roll++) {
      final after = resolve(before.copyWith(rollCount: roll));
      final fallen = targets
          .where((v) => after.sites[v]!.structure == Structure.village)
          .toList();
      expect(fallen, hasLength(1));
      if (before.sites[fallen.single]!.owner == leader) leaderHits++;
      expect(after.lastInvasion, isNot(contains('likelier')));
    }
    // Draws track the forecast odds within a generous margin.
    expect(leaderHits / draws, closeTo(odds[leader]!, 0.08));
    expect(leaderHits, lessThan(draws));
    expect(MatchEngine.invasionForecast(before), contains('likelier'));
  });

  test('replays recorded before drawn raids keep the old target rule', () {
    final played = BalanceSimulation.run(seed: 17, maxRounds: 30).state;
    final header =
        jsonDecode(MatchEngine.exportReplay(played)) as Map<String, dynamic>
          ..remove('weightedRaidsFromEvent');
    final old = MatchEngine.importReplay(jsonEncode(header));
    expect(old.weightedRaidsFromEvent, played.events.length);
    final fresh = MatchEngine.importReplay(MatchEngine.exportReplay(played));
    expect(fresh.weightedRaidsFromEvent, 0);
  });

  for (final size in [const Size(1280, 720), const Size(393, 844)]) {
    testWidgets('leader raid shown in gameplay at $size', (tester) async {
      SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
      await setup(tester);
      tester.view.physicalSize = size;
      await tester.runAsync(loadTabletopArt);
      var state = raid();
      final before = state;
      late StateSetter refresh;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('raid-capture'),
            child: child,
          ),
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) {
                refresh = update;
                return Stack(
                  children: [
                    MatchView(state: state, visibleSeat: 0, onEvent: (_) {}),
                    InvasionFeedback(state: state),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      refresh(() => state = resolve(before));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(state.lastInvasion), findsWidgets);
      expect(tester.takeException(), isNull);
      final dir = Platform.environment['RAID_SCREENSHOTS'];
      if (dir != null) {
        final boundary = tester.renderObject(
          find.byKey(const ValueKey('raid-capture')),
        ) as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$dir/raid-${size.width.toInt()}.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.byKey(const ValueKey('invasion-continue')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
