part of 'main.dart';

extension _AppSetup on _StoneBannerAppState {
  Widget _setupContent(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final compact = isCompactLandscape(context);
      final showHeader = MediaQuery.sizeOf(context).width < 900;
      final header = CompactPageHeader(
        title: 'Match setup',
        onBack: () => _updateView(() => page = Page.home),
        backTooltip: 'Back to Home',
      );
      final optionList = ListView(
        padding: EdgeInsets.all(isCompactLandscape(context) ? 8 : 20),
        children: [
          if (!showHeader)
            Text(
              'Match setup',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          const SizedBox(height: 8),
          Text(
            'Choose who plays. All opponents run locally.',
            style: TextStyle(
              fontSize: 12,
              color: gameColor(context, const Color(0xffabbfc2)),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Game options',
            style: TextStyle(
              color: gameColor(context, const Color(0xffefd6a3)),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Semantics(
                identifier: 'setup-hot-seat',
                child: ChoiceChip(
                  key: ValueKey('setup-hot-seat'),
                  label: const Text('Hot-seat'),
                  selected: !computerOpponents,
                  onSelected: (_) =>
                      _updateSetup(() => computerOpponents = false),
                ),
              ),
              Semantics(
                identifier: 'setup-bots',
                child: ChoiceChip(
                  key: ValueKey('setup-bots'),
                  label: const Text('Vs bots'),
                  selected: computerOpponents,
                  onSelected: (_) =>
                      _updateSetup(() => computerOpponents = true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final count in [3, 4, 5, 6])
                Semantics(
                  identifier: 'setup-seats-$count',
                  child: ChoiceChip(
                    key: ValueKey('setup-seats-$count'),
                    label: Text('$count players'),
                    selected: seats == count,
                    onSelected: (_) => _updateSetup(() {
                      seats = count;
                      if (aiOpponentCount >= seats) aiOpponentCount = seats - 1;
                    }),
                  ),
                ),
            ],
          ),
        ],
      );
      final options = compact
          ? Column(
              children: [
                header,
                Expanded(child: optionList),
              ],
            )
          : optionList;
      final players = Column(
        children: [
          Expanded(
            child: ListView(
              padding: isCompactLandscape(context)
                  ? const EdgeInsets.fromLTRB(10, 8, 10, 4)
                  : const EdgeInsets.fromLTRB(20, 16, 20, 8),
              children: [
                if (isCompactLandscape(context)) ...[
                  Text(
                    'Player names',
                    key: const ValueKey('setup-player-names'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (computerOpponents) ...[
                    const SizedBox(height: 2),
                    const Text(
                      'Computer opponents',
                      style: TextStyle(fontSize: 12),
                    ),
                    Text(
                      '$humanSeats ${humanSeats == 1 ? 'human' : 'humans'} · $aiOpponentCount ${aiOpponentCount == 1 ? 'computer' : 'computers'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: gameColor(context, const Color(0xffabbfc2)),
                      ),
                    ),
                  ],
                ] else
                  Text(
                    computerOpponents ? 'Computer opponents' : 'Your table',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                if (computerOpponents) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (var i = 1; i < seats; i++)
                        Semantics(
                          identifier: 'setup-bot-count-$i',
                          child: ChoiceChip(
                            key: ValueKey('setup-bot-count-$i'),
                            label: Text('$i ${i == 1 ? 'bot' : 'bots'}'),
                            selected: aiOpponentCount == i,
                            onSelected: (_) =>
                                _updateSetup(() => aiOpponentCount = i),
                          ),
                        ),
                    ],
                  ),
                ],
                if (computerOpponents) ...[
                  const SizedBox(height: 12),
                  const Text('Bot difficulty'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final level in BotDifficulty.values)
                        Semantics(
                          identifier: 'setup-difficulty-${level.name}',
                          child: ChoiceChip(
                            key: ValueKey('setup-difficulty-${level.name}'),
                            label: Text(level.label),
                            selected: botDifficulty == level,
                            onSelected: (_) =>
                                _updateSetup(() => botDifficulty = level),
                          ),
                        ),
                    ],
                  ),
                  Text(switch (botDifficulty) {
                    BotDifficulty.easy =>
                      'Relaxed play with fewer actions per turn.',
                    BotDifficulty.medium =>
                      'More active play with less precise planning.',
                    BotDifficulty.hard =>
                      'Full strategy and longer action sequences.',
                  }),
                ],
                if (!isCompactLandscape(context)) ...[
                  const SizedBox(height: 8),
                  Text(
                    switch (true) {
                      _ when computerOpponents =>
                        '$humanSeats ${humanSeats == 1 ? 'human' : 'humans'} · $aiOpponentCount ${aiOpponentCount == 1 ? 'computer' : 'computers'}',
                      _ => '$seats humans · pass the device between turns',
                    },
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffabbfc2)),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Player names',
                    key: const ValueKey('setup-player-names'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  const Text('Choose names for human players'),
                  const SizedBox(height: 16),
                ] else
                  const SizedBox(height: 6),
                for (var i = 0; i < humanSeats; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: isCompactLandscape(context) ? 4 : 10,
                    ),
                    child: Semantics(
                      identifier: 'setup-player-$i',
                      child: TextField(
                        key: ValueKey('setup-player-$i'),
                        controller: names[i],
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Player ${i + 1}',
                          isDense: isCompactLandscape(context),
                          contentPadding: isCompactLandscape(context)
                              ? const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                )
                              : null,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (savedReplay != null &&
                    MatchEngine.importReplay(savedReplay!).phase !=
                        MatchPhase.finished)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Replaces your saved match',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                Semantics(
                  identifier: 'setup-start',
                  child: FilledButton.icon(
                    key: ValueKey('setup-start'),
                    onPressed: () => confirmStart(context),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      savedReplay == null ? 'Start match' : 'Start new match',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
      final content = bounds.maxWidth >= 600
          ? Row(
              children: [
                Expanded(child: options),
                const VerticalDivider(width: 1),
                Expanded(child: players),
              ],
            )
          : Column(
              children: [
                // Two option chips should not take half of a portrait screen.
                if (bounds.maxHeight > bounds.maxWidth)
                  SizedBox(
                    height: math.min(276, bounds.maxHeight * .39),
                    child: options,
                  )
                else
                  Expanded(child: options),
                Expanded(child: players),
              ],
            );
      return Material(
        key: const ValueKey('stone-setup-page'),
        color: gameColor(context, const Color(0xff101e25)),
        child: SafeArea(
          child: showHeader && !compact
              ? Column(
                  children: [
                    header,
                    Expanded(child: content),
                  ],
                )
              : content,
        ),
      );
    },
  );
}
