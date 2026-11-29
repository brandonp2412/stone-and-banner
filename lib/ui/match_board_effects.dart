part of 'match_screen.dart';

extension _MatchBoardEffects on _MatchViewState {
  Widget _roadBreakOverlay() => AnimatedBuilder(
    animation: _roadBreakController,
    builder: (context, child) {
      final t = _roadBreakController.value;
      final fade =
          (t < .12
                  ? t / .12
                  : t > .8
                  ? (1 - t) / .2
                  : 1.0)
              .clamp(0.0, 1.0);
      return Align(
        alignment: const Alignment(0, -.65),
        child: Opacity(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(math.sin(t * math.pi * 28) * 12 * (1 - t), t * 14),
            child: Container(
              key: const ValueKey('crown-road-break-animation'),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: gameColor(context, const Color(0xf52e181c)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: gameColor(context, const Color(0xffff756e)),
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '💔 CROWN ROAD BROKEN',
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffff8c83)),
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '${s.players[_brokenRoadOwner!].id}: $_roadBeforeBreak → $_roadAfterBreak roads'
                    '${_roadAwardLost ? ' · −2 Renown' : ''}',
                  ),
                  const Text('One guard. Your grand road, in pieces.'),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _crownRoadOverlay() => AnimatedBuilder(
    animation: _crownRoadController,
    builder: (context, child) {
      final t = _crownRoadController.value;
      final opacity =
          (t < .16
                  ? t / .16
                  : t > .78
                  ? (1 - t) / .22
                  : 1.0)
              .clamp(0.0, 1.0);
      return Opacity(
        opacity: opacity,
        child: Align(
          alignment: const Alignment(0, -.45),
          child: Transform.scale(
            scale: .78 + .22 * Curves.elasticOut.transform(t.clamp(0.0, 1.0)),
            child: DecoratedBox(
              key: const ValueKey('crown-road-award-animation'),
              decoration: BoxDecoration(
                color: gameColor(context, const Color(0xf5222b32)),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: gameColor(context, const Color(0xffffd680)),
                  width: 2,
                ),
                boxShadow: const [
                  BoxShadow(color: Color(0x99000000), blurRadius: 24),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _tabletopIcon('crownRoad', 48),
                    Text(
                      '🏆 CROWN ROAD!',
                      style: TextStyle(
                        color: gameColor(context, const Color(0xffffde93)),
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${s.players[_crownRoadWinner!].id} · +2 Renown',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _cityFallOverlay() => AnimatedBuilder(
    animation: _cityFallController,
    builder: (context, child) {
      final t = _cityFallController.value;
      final fade =
          (t < .15
                  ? t / .15
                  : t > .82
                  ? (1 - t) / .18
                  : 1.0)
              .clamp(0.0, 1.0);
      final shake = math.sin(t * 64) * (1 - t) * 13;
      final mine = _fallenCityOwner == s.players[viewerSeat].id;
      if (!mine) {
        return Opacity(
          opacity: fade,
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 78, left: 12, right: 12),
              child: Transform.scale(
                scale:
                    .8 + .2 * Curves.easeOutBack.transform(t.clamp(0.0, 1.0)),
                child: DecoratedBox(
                  key: const ValueKey('rival-city-fall-animation'),
                  decoration: BoxDecoration(
                    color: gameColor(context, const Color(0xff183931)),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: gameColor(context, const Color(0xff7fe4b8)),
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(color: Color(0x99000000), blurRadius: 24),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 15,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '🎺  🤡  🎉',
                          style: TextStyle(fontSize: 29),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_fallenCityOwner!} lost a city!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'The royal property market has collapsed.',
                          style: TextStyle(
                            color: gameColor(context, const Color(0xffbde7d4)),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return Opacity(
        opacity: fade,
        child: Container(
          key: const ValueKey('city-fall-animation'),
          color: gameColor(
            context,
            const Color(0xff3c0715),
          ).withValues(alpha: .72),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: LayoutBuilder(
                builder: (context, bounds) => Transform.translate(
                  offset: Offset(shake, math.sin(t * 22) * 5),
                  child: Transform.scale(
                    scale:
                        (0.75 +
                                .38 *
                                    Curves.elasticOut.transform(
                                      t.clamp(0.0, 1.0),
                                    ))
                            .clamp(0.0, 1.0),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: math.min(560, bounds.maxWidth),
                        child: Container(
                          key: const ValueKey('city-fall-panel'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 26,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            color: gameColor(context, const Color(0xff1b101b)),
                            border: Border.all(
                              color: gameColor(
                                context,
                                const Color(0xffff6c43),
                              ),
                              width: 3,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xffff4b22)
                                    .withValues(alpha: .5),
                                blurRadius: 45,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  for (final icon in [
                                    Icons.bolt,
                                    Icons.local_fire_department,
                                    Icons.bolt,
                                  ])
                                    Icon(
                                      icon,
                                      color: gameColor(
                                        context,
                                        const Color(0xffff8861),
                                      ),
                                      size: 36,
                                    ),
                                ],
                              ),
                              Transform.rotate(
                                angle: math.sin(t * 38) * (1 - t) * .23,
                                child: Icon(
                                  Icons.castle_rounded,
                                  color: gameColor(
                                    context,
                                    const Color(0xffff8861),
                                  ),
                                  size: 84,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                mine
                                    ? 'YOUR CITY HAS FALLEN!'
                                    : "${_fallenCityOwner!.toUpperCase()}'S CITY HAS FALLEN!",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: gameColor(
                                    context,
                                    const Color(0xffffd6a3),
                                  ),
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.4,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                mine
                                    ? 'Your proud banners burn. The entire realm mocks your defeat.'
                                    : 'The invaders grind another proud city into dust.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: gameColor(
                                    context,
                                    const Color(0xffffb8aa),
                                  ),
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '−$_fallenCityVp VICTORY ${_fallenCityVp == 1 ? 'POINT' : 'POINTS'}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: gameColor(
                                    context,
                                    const Color(0xffff6555),
                                  ),
                                  fontSize: 21,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
