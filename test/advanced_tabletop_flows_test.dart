import 'board_target_helpers.dart';
import 'action_helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/ui/match_screen.dart';

import 'strategy_cards_test.dart' as fixtures;
import 'stage5_reactions_test.dart' as reactions;

void main() {
  for (final scale in [1.0, 1.6]) {
    for (final response in [
      'Counter: Boundary Dispute',
      'Pass',
      'Skip / timeout fallback',
    ]) {
      testWidgets('Governance $response at scale $scale', (tester) async {
        tester.view.physicalSize = scale == 1
            ? const Size(640, 320)
            : const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        var state = reactions.grant(
          reactions.draft(109).copyWith(phase: MatchPhase.actions),
          1,
          Resource.ore,
          2,
        );
        state = reactions.equip(
          reactions.equip(state, 0, 'political-pressure'),
          1,
          'boundary-dispute',
        );
        state = MatchEngine.apply(
          state,
          MatchEngine.legalCardPlays(
            state,
            0,
          ).firstWhere((e) => e.target == 1 && e.receive == Resource.ore),
        );
        final originalOre = state.players[1].stores[Resource.ore]!;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, refresh) => MatchView(
                  state: state,
                  onEvent: (event) =>
                      refresh(() => state = MatchEngine.apply(state, event)),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Governance challenge'), findsOneWidget);
        expect(find.text('Private hands are concealed'), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(
            ValueKey(switch (response) {
              'Counter: Boundary Dispute' => 'tactical-counter-0',
              'Pass' => 'tactical-pass',
              _ => 'tactical-timeout',
            }),
          ),
          80,
          scrollable: find.descendant(
            of: find.byKey(
              ValueKey(
                'response-${state.tactical!.id}-${state.tactical!.responder}',
              ),
            ),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            ValueKey(switch (response) {
              'Counter: Boundary Dispute' => 'tactical-counter-0',
              'Pass' => 'tactical-pass',
              _ => 'tactical-timeout',
            }),
          ),
        );
        await tester.pumpAndSettle();
        expect(state.tactical, isNull);
        expect(
          state.players[1].stores[Resource.ore],
          originalOre - (response.startsWith('Counter:') ? 0 : 1),
        );
        expect(state.players[0].cards, isEmpty);
        expect(
          state.players[1].cards.length,
          response.startsWith('Counter:') ? 0 : 1,
        );
        reactions.conserved(state);
        expect(tester.takeException(), isNull);
      });
    }
    for (final action in {
      'Fortify': 'fortify',
      'Recruit Guard': 'recruit',
      'Activate Guard': 'activate',
      'Upgrade Guard': 'promote',
      'Move Guard': 'knightMove',
    }.entries) {
      testWidgets('${action.key} through the tabletop at scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = scale == 1
            ? const Size(640, 320)
            : const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final initial = fixtures.prepared();
        var state = initial;
        final accepted = <MatchEvent>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              fontFamily: 'NotoSans',
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, refresh) => MatchView(
                  state: state,
                  onEvent: (event) {
                    accepted.add(event);
                    refresh(() => state = MatchEngine.apply(state, event));
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final map = tester.getRect(find.byKey(const ValueKey('realm-map')));
        await tester.tap(find.byKey(const ValueKey('mobile-open-actions')));
        await tester.pumpAndSettle();
        await scrollToAction(tester, 'build-road');
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(
            ValueKey(
              'build-${action.value == 'knightMove' ? 'guardMove' : action.value}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            ValueKey(
              'build-${action.value == 'knightMove' ? 'guardMove' : action.value}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        int? selectedGuard;
        for (
          var step = 0;
          step < (action.key == 'Move Guard' ? 2 : 1);
          step++
        ) {
          final vertices = switch (action.value) {
            'fortify' => state.sites.keys.where(
              (v) => MatchEngine.legalFort(state, v),
            ),
            'recruit' => Iterable.generate(
              state.topology.vertices.length,
            ).where((v) => MatchEngine.legalRecruit(state, v)),
            'activate' => state.guards.keys.where(
              (v) => MatchEngine.legalActivate(state, v),
            ),
            'promote' => state.guards.keys.where(
              (v) => MatchEngine.legalPromote(state, v),
            ),
            _ =>
              step == 0
                  ? state.guards.keys.where(
                      (v) =>
                          state.guards[v]!.owner == state.active &&
                          state.guards[v]!.active &&
                          state.guards[v]!.actedTurn != state.turnSerial &&
                          MatchEngine.legalGuardDestinations(
                            state,
                            v,
                          ).isNotEmpty,
                    )
                  : MatchEngine.legalGuardDestinations(state, selectedGuard!),
          };
          final target = vertices.first;
          if (action.value == 'knightMove' && step == 0) {
            selectedGuard = target;
          }
          await tapBoardTarget(tester, state, vertex: target);
          expect(tester.takeException(), isNull);
        }
        expect(accepted.single.toJson()['type'], action.value);
        expect(tester.getRect(find.byKey(const ValueKey('realm-map'))), map);
        fixtures.checkConservation(state);
        expect(
          MatchEngine.snapshot(state),
          MatchEngine.snapshot(MatchEngine.apply(initial, accepted.single)),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
