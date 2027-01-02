import 'package:material_ui/material_ui.dart';

import '../engine/board.dart';
import '../engine/match.dart';
import 'compact_layout.dart';
import 'game_colors.dart';
import 'invasion_meter.dart';
import 'labels.dart';
import 'resource_label.dart';

/// Names a retreat junction by the hexes beside it, e.g. "Beside 6 wheat".
String retreatLabel(MatchState state, int vertex) {
  final hexes = [
    for (final t in state.topology.vertices[vertex].tiles)
      if (state.board.tiles[t].land.produces case final good?)
        '${state.board.tiles[t].productionNumber} ${good.displayName}',
  ];
  return hexes.isEmpty
      ? 'Junction ${vertex + 1}'
      : 'Beside ${hexes.join(', ')}';
}

/// Only the public map and this responder’s choices remain visible.
class TacticalPanel extends StatelessWidget {
  const TacticalPanel({
    super.key,
    required this.state,
    required this.onEvent,
    required this.online,
  });
  final MatchState state;
  final ValueChanged<MatchEvent> onEvent;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final w = state.tactical!;
    final responder = w.responder;
    final label = switch (w.kind) {
      TacticalKind.bandit => 'Bandit interception',
      TacticalKind.governance => 'Governance challenge',
      TacticalKind.invasion => 'Invasion emergency aid',
      TacticalKind.retreat => 'Guard pushed back',
    };
    final detail = switch (w.kind) {
      TacticalKind.bandit =>
        'An opponent is trying to steal a random good. '
            'Exhaust one active Guard to prevent the theft.',
      TacticalKind.governance =>
        'A targeted Strategy Card is pending. '
            'Spend the matching countercard to cancel it.',
      TacticalKind.invasion when state.balance.raidAidCap > 0 =>
        'The table can pledge up to ${state.balance.raidAidCap} defence per raid. '
            'Wheat adds 1 and ore adds up to 2.',
      TacticalKind.retreat =>
        '${state.players[w.actor].id} pushed your Guard back. Tap a '
            'glowing junction or pick one. It arrives inactive.',
      TacticalKind.invasion =>
        'One wheat gives +1 defence; one ore gives +2. '
            'Both go to the bank. The aid lasts for this invasion only.',
    };
    return ListView(
      key: ValueKey('response-${w.id}-$responder'),
      padding: const EdgeInsets.all(12),
      children: [
        // The pushed-Guard panel sits under the map, so it stays compact.
        if (w.kind != TacticalKind.retreat) ...[
          Text(
            'Response for ${state.players[responder].id}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
        ],
        Text(
          label,
          style: TextStyle(
            color: gameColor(context, const Color(0xffe5c183)),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(detail, style: TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        if (w.kind == TacticalKind.invasion)
          InvasionMeter(
            state: state,
            compact: MediaQuery.sizeOf(context).width < 900,
          ),
        if (w.kind == TacticalKind.invasion &&
            MediaQuery.sizeOf(context).width >= 900)
          Text('Expected outcome: ${MatchEngine.invasionForecast(state)}'),
        AdaptiveActionRow(
          children: [
            if (w.kind == TacticalKind.bandit &&
                MatchEngine.canIntercept(state, responder))
              FilledButton.icon(
                key: ValueKey('tactical-intercept'),
                onPressed: () => onEvent(
                  RespondTactical(w.id, responder, TacticalChoice.intercept),
                ),
                icon: const Icon(Icons.shield_outlined),
                label: const Text('Intercept with Guard'),
              ),
            if (w.kind == TacticalKind.retreat && w.guardMove != null)
              for (final v in MatchEngine.retreatChoices(
                state,
                w.guardMove!.from,
                w.guardMove!.to,
              ))
                FilledButton.icon(
                  key: ValueKey('tactical-retreat-$v'),
                  onPressed: () => onEvent(
                    RespondTactical(
                      w.id,
                      responder,
                      TacticalChoice.retreat,
                      vertex: v,
                    ),
                  ),
                  icon: const Icon(Icons.u_turn_left),
                  label: Text(retreatLabel(state, v)),
                ),
            if (w.kind == TacticalKind.governance)
              for (final i in MatchEngine.counterCards(
                state,
                responder,
                w.card!,
              ))
                FilledButton.icon(
                  key: ValueKey('tactical-counter-$i'),
                  onPressed: () => onEvent(
                    RespondTactical(
                      w.id,
                      responder,
                      TacticalChoice.counter,
                      cardIndex: i,
                    ),
                  ),
                  icon: const Icon(Icons.gavel_outlined),
                  label: Text(
                    'Counter: ${state.players[responder].cards[i].definition.name}',
                  ),
                ),
            if (w.kind == TacticalKind.invasion)
              for (final good in [Resource.wheat, Resource.ore])
                if ((state.players[responder].stores[good] ?? 0) > 0)
                  FilledButton.icon(
                    key: ValueKey('tactical-aid-${good.name}'),
                    onPressed: () => onEvent(
                      RespondTactical(
                        w.id,
                        responder,
                        TacticalChoice.aid,
                        good: good,
                      ),
                    ),
                    icon: const Icon(Icons.volunteer_activism_outlined),
                    label: ResourceLabel(
                      'Pledge 1 ${good.displayName}',
                      showNames: true,
                    ),
                  ),
            if (w.kind != TacticalKind.retreat)
              OutlinedButton(
                key: ValueKey('tactical-pass'),
                onPressed: () => onEvent(
                  RespondTactical(w.id, responder, TacticalChoice.pass),
                ),
                child: const Text('Pass'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (w.kind != TacticalKind.retreat)
          Text(
            state.reactionsUsed.contains(responder)
                ? 'You have already responded this round.'
                : 'You can respond once this round.',
            style: const TextStyle(fontSize: 12),
          ),
        if (!online)
          TextButton(
            onPressed: () => onEvent(TimeoutTactical(w.id, responder)),
            child: Text(
              w.kind == TacticalKind.retreat
                  ? 'Let the game pick'
                  : 'Skip for now',
              key: const ValueKey('tactical-timeout'),
            ),
          ),
      ],
    );
  }
}

/// The compact pushed-Guard picker that sits under the map on phones, so the
/// board keeps its full size and the glowing junctions stay in view.
class RetreatPanel extends StatelessWidget {
  const RetreatPanel({
    super.key,
    required this.state,
    required this.onEvent,
    required this.online,
  });
  final MatchState state;
  final ValueChanged<MatchEvent> onEvent;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final w = state.tactical!;
    return Padding(
      key: ValueKey('retreat-panel-${w.id}'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${state.players[w.actor].id} pushed your Guard back. '
            'Tap a glowing junction on the map to send it there.',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: gameColor(context, const Color(0xffe5c183)),
            ),
          ),
          if (!online)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey('tactical-timeout'),
                onPressed: () => onEvent(TimeoutTactical(w.id, w.responder)),
                child: const Text('Let the game pick'),
              ),
            ),
        ],
      ),
    );
  }
}
