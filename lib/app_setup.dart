part of 'main.dart';

extension _AppSetup on _StoneBannerAppState {
  Widget _setupContent(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final optionList = ListView(
        padding: EdgeInsets.all(isCompactLandscape(context) ? 8 : 20),
        children: [
          if (!isCompactLandscape(context))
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
              ChoiceChip(
                label: const Text('Hot-seat'),
                selected: !computerOpponents,
                onSelected: (_) =>
                    _updateSetup(() => computerOpponents = false),
              ),
              ChoiceChip(
                label: const Text('Vs bots'),
                selected: computerOpponents,
                onSelected: (_) => _updateSetup(() => computerOpponents = true),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final count in [3, 4, 5, 6])
                ChoiceChip(
                  label: Text('$count players'),
                  selected: seats == count,
                  onSelected: (_) => _updateSetup(() {
                    seats = count;
                    if (aiOpponentCount >= seats) aiOpponentCount = seats - 1;
                  }),
                ),
            ],
          ),
        ],
      );
      final options = isCompactLandscape(context)
          ? Column(
              children: [
                CompactPageHeader(
                  title: 'Match setup',
                  onBack: () => _updateView(() => page = Page.home),
                  backTooltip: 'Back to Home',
                ),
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
                        ChoiceChip(
                          label: Text('$i ${i == 1 ? 'bot' : 'bots'}'),
                          selected: aiOpponentCount == i,
                          onSelected: (_) =>
                              _updateSetup(() => aiOpponentCount = i),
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
                        ChoiceChip(
                          label: Text(level.label),
                          selected: botDifficulty == level,
                          onSelected: (_) =>
                              _updateSetup(() => botDifficulty = level),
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
                    computerOpponents
                        ? '$humanSeats ${humanSeats == 1 ? 'human' : 'humans'} · $aiOpponentCount ${aiOpponentCount == 1 ? 'computer' : 'computers'}'
                        : '$seats humans · pass the device between turns',
                    style: TextStyle(
                      color: gameColor(context, const Color(0xffabbfc2)),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Player names',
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
                    child: TextField(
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
                FilledButton.icon(
                  onPressed: () => confirmStart(context),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    savedReplay == null ? 'Start match' : 'Start new match',
                  ),
                ),
              ],
            ),
          ),
        ],
      );
      return Material(
        key: const ValueKey('stone-setup-page'),
        color: gameColor(context, const Color(0xff101e25)),
        child: SafeArea(
          child: bounds.maxWidth >= 600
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
                ),
        ),
      );
    },
  );
}
