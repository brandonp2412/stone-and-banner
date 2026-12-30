import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'game_notice.dart';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateSettings extends StatefulWidget {
  const AppUpdateSettings({super.key, required this.compact});

  final bool compact;

  @override
  State<AppUpdateSettings> createState() => _AppUpdateSettingsState();
}

class _AppUpdateSettingsState extends State<AppUpdateSettings>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('stone_and_banner/updates');

  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();
  Map<String, bool> _status = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await _channel.invokeMapMethod<String, bool>('status');
      if (mounted) setState(() => _status = status ?? {});
    } on MissingPluginException {
      // The Android updater is unavailable in widget tests.
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    setState(() => _busy = true);
    try {
      await _channel.invokeMethod<void>('setEnabled', enabled);
      await _refresh();
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          GameNotice.snackBar(context, 'Could not change automatic updates.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateNow() async {
    setState(() => _busy = true);
    String message;
    try {
      final outcome = await _channel.invokeMethod<String>('updateNow');
      message = switch (outcome) {
        'current' => 'You’re running the latest version.',
        'ready' => 'Update downloaded. Android will install it when possible.',
        'permission' =>
          'Allow app installs in Android settings, then try again.',
        'busy' => 'An update check is already running. Try again shortly.',
        'multiplayer' => 'Finish your multiplayer session before updating.',
        _ => 'Could not update. Please try again.',
      };
    } on PlatformException {
      message = 'Could not update. Please try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(GameNotice.snackBar(context, message));
    }
  }

  static final _sourceUrl = Uri.parse(
    'https://github.com/brandonp2412/stone-and-banner',
  );
  static final _privacyUrl = _sourceUrl.replace(
    path: '${_sourceUrl.path}/blob/main/PRIVACY.md',
  );
  static final _releasesUrl = _sourceUrl.replace(
    path: '${_sourceUrl.path}/releases',
  );

  Future<void> _openLink(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // Show the same feedback when no browser can open the link.
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(GameNotice.snackBar(context, 'Could not open link.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final padding = widget.compact
        ? const EdgeInsets.symmetric(horizontal: 10)
        : null;
    final enabled = _status['enabled'] ?? false;
    final permitted = _status['permitted'] ?? false;
    return Column(
      children: [
        if (_status['supported'] == true)
          SwitchListTile(
            dense: widget.compact,
            contentPadding: padding,
            title: const Text('Automatic updates'),
            subtitle: Text(switch (true) {
              _ when enabled && !permitted =>
                'Allow Stone & Banner to install apps in Android settings.',
              _ =>
                _status['needsConfirmation'] == true
                    ? 'Android blocked the automatic install. Check Android’s install settings.'
                    : 'Download updates in the background and install them when you open the game.',
            }),
            value: enabled,
            onChanged: _busy ? null : _setEnabled,
          ),
        if (enabled && !permitted)
          TextButton(
            onPressed: _busy ? null : () => _setEnabled(true),
            child: const Text('Open Android settings'),
          ),
        if (_status['supported'] == true)
          TextButton.icon(
            key: const ValueKey<String>('settings-update-now'),
            onPressed: _busy ? null : _updateNow,
            icon: const Icon(Icons.system_update),
            label: Text(_busy ? 'Working…' : 'Update now'),
          ),
        FutureBuilder<PackageInfo>(
          future: _packageInfo,
          builder: (context, snapshot) => ListTile(
            key: const ValueKey<String>('settings-app-version'),
            dense: widget.compact,
            contentPadding: padding,
            title: const Text('App version'),
            subtitle: Text(
              snapshot.data?.version ??
                  (snapshot.hasError ? 'Unavailable' : 'Loading…'),
            ),
            trailing: const Icon(Icons.open_in_new, size: 20),
            onTap: () => _openLink(_releasesUrl),
          ),
        ),
        ListTile(
          key: const ValueKey<String>('settings-source-code'),
          dense: widget.compact,
          contentPadding: padding,
          title: const Text('Source code'),
          trailing: const Icon(Icons.open_in_new, size: 20),
          onTap: () => _openLink(_sourceUrl),
        ),
        ListTile(
          key: const ValueKey<String>('settings-privacy-policy'),
          dense: widget.compact,
          contentPadding: padding,
          title: const Text('Privacy policy'),
          trailing: const Icon(Icons.open_in_new, size: 20),
          onTap: () => _openLink(_privacyUrl),
        ),
      ],
    );
  }
}
