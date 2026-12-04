import 'package:flutter_test/flutter_test.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';

import '../tool/make_screenshot_replay.dart';

void main() {
  for (final scene in screenshotScenes) {
    test(
      'screenshot replay $scene has the requested scene and is deterministic',
      () {
        final replay = generateScreenshotReplay(scene);
        final state = MatchEngine.importReplay(replay);
        expect(generateScreenshotReplay(scene), replay);
        switch (scene) {
          case 'setup':
            expect(state.phase, MatchPhase.setupVillage);
          case 'roll':
            expect(state.phase, MatchPhase.roll);
            expect(state.round, greaterThanOrEqualTo(2));
            expect(state.active, 0);
          case 'finished':
            expect(state.phase, MatchPhase.finished);
          default:
            expect(state.phase, MatchPhase.actions);
            expect(state.active, 0);
            expect(state.round, greaterThanOrEqualTo(6));
            expect(state.tactical, isNull);
            expect(state.pendingDiscards, isEmpty);
            expect(
              state.offers.where((o) => o.canRespond(0) || o.proposer == 0),
              isEmpty,
            );
            if (scene == 'cards') expect(state.current.cards, isNotEmpty);
            if (scene == 'bank') {
              expect(
                Resource.values.any(
                  (good) =>
                      (state.current.stores[good] ?? 0) >=
                      MatchEngine.tradeRate(state, 0, good),
                ),
                isTrue,
              );
            }
        }
      },
    );
  }
}
