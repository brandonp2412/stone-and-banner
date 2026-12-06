part of 'main.dart';

extension _AppSettings on _StoneBannerAppState {
  Future<void> _showSettings(BuildContext context) async {
    final preferences = SharedPreferences.getInstance();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatefulBuilder(
          builder: (context, refresh) {
            final compact = isCompactLandscape(context);
            final tilePadding = compact
                ? const EdgeInsets.symmetric(horizontal: 10)
                : null;
            final hints = FutureBuilder<SharedPreferences>(
              future: preferences,
              builder: (_, snapshot) {
                final prefs = snapshot.data;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('settings-gameplay-hints'),
                      dense: compact,
                      contentPadding: tilePadding,
                      title: const Text('Gameplay hints'),
                      value: prefs?.getBool('gameplay_hints_enabled') ?? true,
                      onChanged: prefs == null
                          ? null
                          : (value) async {
                              await prefs.setBool(
                                'gameplay_hints_enabled',
                                value,
                              );
                              if (context.mounted) refresh(() {});
                            },
                    ),
                    if (prefs
                            ?.getStringList('gameplay_hints_seen_v1')
                            ?.isNotEmpty ??
                        false)
                      TextButton.icon(
                        key: const ValueKey('settings-reset-hints'),
                        onPressed: () async {
                          await prefs!.remove('gameplay_hints_seen_v1');
                          if (context.mounted) refresh(() {});
                        },
                        icon: const Icon(Icons.replay, size: 18),
                        label: const Text('Show first-time hints again'),
                      ),
                  ],
                );
              },
            );
            final icons = ValueListenableBuilder<ResourceIconStyle>(
              valueListenable: resourceIconStyle,
              builder: (context, style, _) => Semantics(
                identifier: 'settings-resource-icons',
                child: ListTile(
                  key: const ValueKey<String>('settings-resource-icons'),
                  dense: compact,
                  contentPadding: tilePadding,
                  title: const Text('Resource icons'),
                  subtitle: Text(style.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showResourceIconPicker(context),
                ),
              ),
            );
            final appearance = ListTile(
              dense: compact,
              contentPadding: tilePadding,
              title: const Text('Appearance'),
              trailing: DropdownButton<ThemeMode>(
                value: themeMode,
                isDense: compact,
                items: [
                  for (final mode in ThemeMode.values)
                    DropdownMenuItem(
                      value: mode,
                      child: Text(
                        '${mode.name[0].toUpperCase()}${mode.name.substring(1)}',
                      ),
                    ),
                ],
                onChanged: (value) async {
                  if (value == null) return;
                  _updateView(() => themeMode = value);
                  refresh(() {});
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setString('themeMode', value.name);
                },
              ),
            );
            final background = SwitchListTile(
              dense: compact,
              contentPadding: tilePadding,
              title: const Text('Pause offline games in background'),
              subtitle: compact
                  ? null
                  : const Text('Online games always continue.'),
              value: pauseInBackground,
              onChanged: (value) async {
                _updateView(() => pauseInBackground = value);
                refresh(() {});
                _syncAi();
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool('pauseInBackground', value);
              },
            );
            final push = _friends.push;
            final notifications = Semantics(
              identifier: 'settings-push-notifications',
              child: SwitchListTile(
                key: const ValueKey('settings-push-notifications'),
                dense: compact,
                contentPadding: tilePadding,
                title: const Text('Multiplayer notifications'),
                value: push.enabled,
                onChanged: (value) async {
                  final success = await push.setEnabled(value);
                  if (!context.mounted) return;
                  refresh(() {});
                  if (!success) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Notifications unavailable'),
                      ),
                    );
                  }
                },
              ),
            );
            final skipBots = SwitchListTile(
              dense: compact,
              contentPadding: tilePadding,
              title: const Text('Auto-skip bot moves'),
              value: autoSkipBots,
              onChanged: (value) {
                _setAutoSkipBots(value);
                refresh(() {});
              },
            );
            final delay = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  dense: compact,
                  contentPadding: tilePadding,
                  title: const Text('Computer action delay'),
                  trailing: compact
                      ? Text('${aiDelaySeconds.toStringAsFixed(1)}s')
                      : null,
                  subtitle: compact
                      ? null
                      : Text(
                          '${aiDelaySeconds.toStringAsFixed(1)} seconds · press Space to finish computer turns immediately',
                        ),
                ),
                Slider(
                  value: aiDelaySeconds,
                  min: 0.2,
                  max: 5,
                  divisions: 24,
                  onChanged: (value) async {
                    _updateView(() => aiDelaySeconds = value);
                    ai.delay = Duration(milliseconds: (value * 1000).round());
                    refresh(() {});
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setDouble('aiDelaySeconds', value);
                  },
                ),
              ],
            );
            return Scaffold(
              appBar: compact || MediaQuery.sizeOf(context).width < 900
                  ? null
                  : AppBar(title: const Text('Settings')),
              body: compact
                  ? SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          children: [
                            CompactPageHeader(
                              title: 'Settings',
                              onBack: () => Navigator.of(context).pop(),
                            ),
                            const Divider(height: 1),
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: ListView(
                                      children: [
                                        const MenuSection(
                                          'Visual style',
                                          icon: Icons.palette_outlined,
                                        ),
                                        icons,
                                        appearance,
                                        const MenuSection(
                                          'Gameplay',
                                          icon: Icons.sports_esports_outlined,
                                        ),
                                        hints,
                                      ],
                                    ),
                                  ),
                                  const VerticalDivider(width: 1),
                                  Expanded(
                                    child: ListView(
                                      children: [
                                        const MenuSection(
                                          'Computer turns',
                                          icon: Icons.smart_toy_outlined,
                                        ),
                                        background,
                                        skipBots,
                                        if (push.canReceive) notifications,
                                        delay,
                                        const MenuSection(
                                          'Updates',
                                          icon: Icons.system_update,
                                        ),
                                        const AppUpdateSettings(compact: true),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : SafeArea(
                      child: Column(
                        children: [
                          if (MediaQuery.sizeOf(context).width < 900)
                            CompactPageHeader(
                              title: 'Settings',
                              onBack: () => Navigator.of(context).pop(),
                            ),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 620,
                                ),
                                child: ListView(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  children: [
                                    const MenuSection(
                                      'Visual style',
                                      icon: Icons.palette_outlined,
                                    ),
                                    icons,
                                    appearance,
                                    const MenuSection(
                                      'Gameplay',
                                      icon: Icons.sports_esports_outlined,
                                    ),
                                    hints,
                                    background,
                                    const MenuSection(
                                      'Computer turns',
                                      icon: Icons.smart_toy_outlined,
                                    ),
                                    skipBots,
                                    if (push.canReceive) notifications,
                                    delay,
                                    const MenuSection(
                                      'Updates',
                                      icon: Icons.system_update,
                                    ),
                                    const AppUpdateSettings(compact: false),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }
}
