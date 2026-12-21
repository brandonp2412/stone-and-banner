import 'package:material_ui/material_ui.dart';

import 'compact_layout.dart';
import 'rules_figures.dart';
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
                                        leading: RuleSectionArt(section.id),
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
                                      leading: RuleSectionArt(section.id),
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

class _RuleText extends StatelessWidget {
  const _RuleText({required this.section, required this.entry});

  final String section;
  final RuleEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.45);
    final figure = ruleFigure(section, entry.title);
    final track = developmentTrack(section, entry.title);
    final heading = Semantics(
      header: true,
      child: Text(
        entry.title,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    if (section.startsWith('deck-')) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RuleCardArt(entry.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  const SizedBox(height: 4),
                  Text(entry.text, style: body),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final terrainOnly =
        section == 'harvest' && entry.title == 'What each terrain produces';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading,
          const SizedBox(height: 8),
          if (track != null)
            RuleTierList(track: track, text: entry.text)
          else ...[
            if (figure != null) ...[figure, const SizedBox(height: 10)],
            // The terrain grid states every yield; keep the sentence for
            // screen readers only.
            if (terrainOnly)
              Semantics(label: entry.text, child: const SizedBox.shrink())
            else
              Text(entry.text, style: body),
          ],
        ],
      ),
    );
  }
}
