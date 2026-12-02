import 'package:flutter/material.dart';

import '../engine/board.dart';
import '../engine/match.dart';
import 'compact_layout.dart';
import 'labels.dart';
import 'resource_icon.dart';
import 'rules_reference.dart';

class RulesPage extends StatefulWidget {
  const RulesPage({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  static final _wordBreak = RegExp(r'[^a-z0-9]+');

  String _normalize(String text) =>
      text.toLowerCase().replaceAll(_wordBreak, ' ').trim();

  void _updateSearch() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {});
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _normalize(_search.text);
    final terms = query.isEmpty ? const <String>[] : query.split(' ');
    final searching = terms.isNotEmpty;
    final sections = <RuleSection>[
      for (final section in rulesReference)
        if (!searching)
          section
        else
          (
            id: section.id,
            title: section.title,
            entries: section.entries.where((entry) {
              final words = _normalize(
                '${section.title} ${entry.title} ${entry.text}',
              ).split(' ');
              return terms.every(
                (term) => words.any((word) => word.startsWith(term)),
              );
            }).toList(),
          ),
    ]..removeWhere((section) => section.entries.isEmpty);

    return SafeArea(
      child: Column(
        children: [
          if (MediaQuery.sizeOf(context).width < 900)
            CompactPageHeader(
              title: 'The founding rules',
              onBack: widget.onBack,
              backTooltip: 'Back to Home',
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (MediaQuery.sizeOf(context).width >= 900)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Text(
                          'The founding rules',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: TextField(
                        key: const ValueKey('rules-search'),
                        controller: _search,
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        onChanged: (_) => _updateSearch(),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          labelText: 'Search rules',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  key: const ValueKey('rules-clear-search'),
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _search.clear();
                                    _updateSearch();
                                  },
                                  icon: const Icon(Icons.clear),
                                ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: sections.isEmpty ? 1 : sections.length,
                        itemBuilder: (context, index) {
                          if (sections.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Semantics(
                                liveRegion: true,
                                child: const Text(
                                  'No rules match your search.',
                                ),
                              ),
                            );
                          }
                          final section = sections[index];
                          final entries = [
                            for (final entry in section.entries)
                              _RuleText(section: section.id, entry: entry),
                          ];
                          final icon = _sectionIcon(section.id);
                          return Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            margin: const EdgeInsets.only(bottom: 8),
                            clipBehavior: Clip.antiAlias,
                            child: searching
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      ListTile(
                                        leading: Icon(icon),
                                        title: Semantics(
                                          header: true,
                                          child: Text(section.title),
                                        ),
                                      ),
                                      ...entries,
                                    ],
                                  )
                                : Semantics(
                                    identifier: 'rules-section-${section.id}',
                                    child: ExpansionTile(
                                      key: PageStorageKey(section.id),
                                      leading: Icon(icon),
                                      expandedCrossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      title: Text(
                                        section.title,
                                        key: ValueKey(
                                          'rules-section-${section.id}',
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      children: entries,
                                    ),
                                  ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

IconData _sectionIcon(String id) => switch (id) {
  'setup' => Icons.flag_outlined,
  'renown' => Icons.emoji_events_outlined,
  'harvest' => Icons.casino_outlined,
  'bandit' => Icons.visibility_off_outlined,
  'building' => Icons.fort_outlined,
  'trade' => Icons.swap_horiz_rounded,
  'developments' => Icons.upgrade_rounded,
  'guards' => Icons.shield_outlined,
  'invasions' => Icons.warning_amber_rounded,
  'reactions' => Icons.sentiment_satisfied_alt,
  _ => Icons.style_outlined,
};

class _RuleText extends StatelessWidget {
  const _RuleText({required this.section, required this.entry});

  final String section;
  final RuleEntry entry;

  @override
  Widget build(BuildContext context) {
    final (building, cost) = section == 'building'
        ? switch (entry.title) {
            'Road' => ('road', MatchEngine.roadCost),
            'Village' => ('village', MatchEngine.villageCost),
            'Town' => ('town', MatchEngine.townCost),
            'Capital' => ('capital', MatchEngine.capitalCost),
            'Fortification' => ('defense', MatchEngine.fortCost),
            _ => (null, null),
          }
        : (null, null);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              entry.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (section == 'harvest' &&
              entry.title == 'What each terrain produces')
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final land in Land.values)
                  Chip(
                    avatar: Image.asset(
                      'assets/art/tabletop/${land.name}.png',
                      excludeFromSemantics: true,
                    ),
                    label: Text(
                      '${terrainLabel(land)} · ${land.produces?.displayName ?? 'No goods'}',
                    ),
                  ),
              ],
            )
          else ...[
            if (building != null && cost != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Image.asset(
                      'assets/art/tabletop/$building.png',
                      width: 44,
                      height: 36,
                      excludeFromSemantics: true,
                    ),
                    for (final good in cost.entries)
                      Chip(
                        avatar: ResourceIcon(good.key, size: 20),
                        label: Text('${good.value}'),
                      ),
                  ],
                ),
              ),
            Text(
              entry.text,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}
