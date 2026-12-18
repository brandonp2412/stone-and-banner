part of 'main.dart';

extension _AppSettings on _StoneBannerAppState {
  Future<void> _showSettings(BuildContext context) async {
    final preferences = SharedPreferences.getInstance();
    if (friendsAvailable) unawaited(_friends.prepareNotifications());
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
            final multiplayer = ListenableBuilder(
              listenable: _friends,
              builder: (context, _) => Column(
                children: [
                  FutureBuilder<SharedPreferences>(
                    future: preferences,
                    builder: (context, snapshot) {
                      final name =
                          _friends.displayName ??
                          snapshot.data?.getString(playerNameKey);
                      return Semantics(
                        identifier: 'settings-player-name',
                        child: ListTile(
                          key: const ValueKey('settings-player-name'),
                          dense: compact,
                          contentPadding: tilePadding,
                          leading: const Icon(Icons.badge_outlined),
                          title: const Text('Player name'),
                          subtitle: Text(name ?? 'Not set'),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () async {
                            await showPlayerNameDialog(context, _friends);
                            if (context.mounted) refresh(() {});
                          },
                        ),
                      );
                    },
                  ),
                  if (friendsAvailable && _friends.notificationsSupported)
                    Semantics(
                      identifier: 'settings-invite-notifications',
                      child: SwitchListTile(
                        key: const ValueKey('settings-invite-notifications'),
                        dense: compact,
                        contentPadding: tilePadding,
                        secondary: const Icon(Icons.notifications_outlined),
                        title: const Text('Invitation notifications'),
                        subtitle: _friends.enablingNotifications
                            ? const Text('Turning on…')
                            : null,
                        value:
                            _friends.notificationsEnabled ||
                            _friends.enablingNotifications,
                        onChanged:
                            _friends.notificationsReady ||
                                _friends.notificationsEnabled
                            ? (value) => _setInviteNotifications(context, value)
                            : null,
                      ),
                    ),
                ],
              ),
            );
            final dataTransfer = Column(
              children: [
                ListTile(
                  key: const ValueKey<String>('settings-export-data'),
                  dense: compact,
                  contentPadding: tilePadding,
                  leading: const Icon(Icons.upload_file),
                  title: const Text('Export app data'),
                  subtitle: compact
                      ? null
                      : const Text(
                          'Save settings, current game and history to a file.',
                        ),
                  onTap: () => _exportAppData(context),
                ),
                ListTile(
                  key: const ValueKey<String>('settings-share-data'),
                  dense: compact,
                  contentPadding: tilePadding,
                  leading: const Icon(Icons.share),
                  title: const Text('Share app data'),
                  subtitle: compact
                      ? null
                      : const Text('Send the export to another device.'),
                  onTap: () => _shareAppData(context),
                ),
                ListTile(
                  key: const ValueKey<String>('settings-import-data'),
                  dense: compact,
                  contentPadding: tilePadding,
                  leading: const Icon(Icons.download),
                  title: const Text('Import app data'),
                  subtitle: compact
                      ? null
                      : const Text(
                          'Replace everything on this device with an export.',
                        ),
                  onTap: () async {
                    await _importAppData(context);
                    if (context.mounted) refresh(() {});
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
                                        delay,
                                        const MenuSection(
                                          'Updates',
                                          icon: Icons.system_update,
                                        ),
                                        const AppUpdateSettings(compact: true),
                                        const MenuSection(
                                          'Data',
                                          icon: Icons.storage_outlined,
                                        ),
                                        dataTransfer,
                                        const MenuSection(
                                          'Multiplayer',
                                          icon: Icons.groups_outlined,
                                        ),
                                        multiplayer,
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
                                    delay,
                                    const MenuSection(
                                      'Updates',
                                      icon: Icons.system_update,
                                    ),
                                    const AppUpdateSettings(compact: false),
                                    const MenuSection(
                                      'Data',
                                      icon: Icons.storage_outlined,
                                    ),
                                    dataTransfer,
                                    const MenuSection(
                                      'Multiplayer',
                                      icon: Icons.groups_outlined,
                                    ),
                                    multiplayer,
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

  Future<void> _setInviteNotifications(BuildContext context, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (on) {
        await _friends.enableNotifications();
      } else {
        await _friends.disableNotifications();
      }
    } on StateError catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _exportAppData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().toIso8601String().substring(0, 10);
      final saved = await FilePicker.saveFile(
        fileName: 'stone-and-banner-data-$now.json',
        bytes: Uint8List.fromList(utf8.encode(AppDataTransfer.export(prefs))),
        mimeType: 'application/json',
        dialogTitle: 'Export app data',
      );
      if (saved != null && context.mounted) {
        messenger.showSnackBar(
          GameNotice.snackBar(context, 'Exported app data.'),
        );
      }
    } on Object {
      if (!context.mounted) return;
      messenger.showSnackBar(
        GameNotice.snackBar(context, 'Could not export app data.'),
      );
    }
  }

  Future<void> _shareAppData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().toIso8601String().substring(0, 10);
      final name = 'stone-and-banner-data-$now.json';
      final bytes = Uint8List.fromList(
        utf8.encode(AppDataTransfer.export(prefs)),
      );
      // XFile.fromData needs path_provider's JNI bridge, which fails in
      // release builds, so share a file in the system temp directory.
      final File? temp = kIsWeb
          ? null
          : File('${Directory.systemTemp.path}/$name');
      await temp?.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            temp == null
                ? XFile.fromData(bytes, mimeType: 'application/json')
                : XFile(temp.path, mimeType: 'application/json'),
          ],
          fileNameOverrides: [name],
          title: 'Stone & Banner app data',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } on Object catch (e, st) {
      debugPrint('share app data failed: $e\n$st');
      if (!context.mounted) return;
      messenger.showSnackBar(
        GameNotice.snackBar(context, 'Could not share app data.'),
      );
    }
  }

  Future<void> _importAppData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.any,
        dialogTitle: 'Import app data',
      );
      if (picked.isEmpty) return;
      final bytes = await picked.first.readAsBytes();
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Replace app data?'),
          content: const Text(
            'This replaces all settings, the current game and match history on this device.',
          ),
          actions: [
            TextButton(
              key: const ValueKey<String>('import-data-cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('import-data-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      final prefs = await SharedPreferences.getInstance();
      await AppDataTransfer.import(prefs, utf8.decode(bytes));
      await _loadSaved();
      if (!context.mounted) return;
      messenger.showSnackBar(
        GameNotice.snackBar(context, 'Imported app data.'),
      );
    } on FormatException catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(GameNotice.snackBar(context, e.message));
    } on Object {
      if (!context.mounted) return;
      messenger.showSnackBar(
        GameNotice.snackBar(context, 'Could not import app data.'),
      );
    }
  }
}
