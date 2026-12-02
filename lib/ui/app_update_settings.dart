import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'game_notice.dart';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
        FutureBuilder<PackageInfo>(
          future: _packageInfo,
          builder: (context, snapshot) => ListTile(
            dense: widget.compact,
            contentPadding: padding,
            title: const Text('App version'),
            subtitle: Text(snapshot.data?.version ?? '—'),
          ),
        ),
      ],
    );
  }
}
