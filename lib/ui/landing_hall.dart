import '../network/friends.dart' show friendsAvailable;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'game_colors.dart';

class LandingHall extends StatelessWidget {
  const LandingHall({
    super.key,
    required this.onNew,
    required this.onSettings,
    required this.onContinue,
    this.onReconnect,
    required this.onRules,
    required this.onImport,
    required this.onHistory,
    required this.onLan,
    required this.onP2p,
    required this.onFriends,
  });
  final VoidCallback onNew, onRules, onImport, onHistory, onLan, onSettings;
  final VoidCallback? onP2p;
  final VoidCallback onFriends;
  final VoidCallback? onContinue, onReconnect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final landscape = box.maxWidth > box.maxHeight;
      final compact = landscape && box.maxHeight < 560;
      final gold = gameColor(context, const Color(0xffe5c183));
      final ink = gameColor(context, const Color(0xff182a31));
      final muted = gameColor(context, const Color(0xffadc4c6));

      Widget action(
        String id,
        String label,
        IconData icon,
        VoidCallback callback, {
        bool primary = false,
        bool prominent = false,
      }) {
        final secondaryHeight = compact ? 36.0 : 48.0;
        final style = OutlinedButton.styleFrom(
          minimumSize: Size.fromHeight(compact ? 40 : 48),
          foregroundColor: primary ? ink : gold,
          backgroundColor: primary ? gold : null,
          side: BorderSide(color: gold),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        );
        return Semantics(
          identifier: id,
          child: prominent
              ? OutlinedButton.icon(
                  key: ValueKey(id),
                  onPressed: callback,
                  style: style,
                  icon: Icon(icon, size: 18),
                  label: Text(label),
                )
              : TextButton.icon(
                  key: ValueKey(id),
                  onPressed: callback,
                  style: TextButton.styleFrom(
                    foregroundColor: gold,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.fromHeight(secondaryHeight),
                    textStyle: const TextStyle(fontSize: 15),
                  ),
                  icon: Icon(icon, size: 20),
                  label: Text(label),
                ),
        );
      }

      final artwork = Image.asset(
        'assets/art/stone_banner_crest.jpg',
        fit: BoxFit.cover,
        semanticLabel: 'Stone & Banner emblem',
      );
      final menu = Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 24,
          vertical: compact ? 8 : 20,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Stone & Banner',
                style: TextStyle(
                  fontSize: switch (true) {
                    _ when compact => 25,
                    _ when box.maxWidth > 900 => 44,
                    _ => 32,
                  },
                  fontWeight: FontWeight.w800,
                  color: gold,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Build, trade and defend your way to 17 Renown.',
                style: TextStyle(
                  color: muted,
                  fontSize: box.maxWidth > 900 ? 16 : 14,
                ),
              ),
              SizedBox(height: compact ? 8 : 22),
              if (onReconnect != null) ...[
                action(
                  'home-reconnect',
                  'Reconnect to multiplayer',
                  Icons.link,
                  onReconnect!,
                  primary: true,
                  prominent: true,
                ),
                const SizedBox(height: 8),
              ],
              if (onContinue != null) ...[
                action(
                  'home-continue',
                  'Continue',
                  Icons.play_arrow_rounded,
                  onContinue!,
                  primary: onReconnect == null,
                  prominent: true,
                ),
                const SizedBox(height: 8),
              ],
              action(
                'home-new-match',
                'Play offline',
                Icons.sports_esports_outlined,
                onNew,
                primary: onContinue == null && onReconnect == null,
                prominent: true,
              ),
              const SizedBox(height: 8),
              action(
                'home-multiplayer',
                'Multiplayer',
                Icons.groups_outlined,
                onLan,
                prominent: true,
              ),
              SizedBox(height: compact ? 4 : 14),
              const Divider(height: 1),
              LayoutBuilder(
                builder: (context, bounds) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final columns = bounds.maxWidth >= 310 * scale ? 2 : 1;
                  final width = bounds.maxWidth / columns;
                  return Wrap(
                    children: [
                      for (final child in [
                        if (friendsAvailable)
                          action(
                            'home-friends',
                            'Friends',
                            Icons.people_outline,
                            onFriends,
                          ),
                        action(
                          'home-rules',
                          'Learn the rules',
                          Icons.menu_book_outlined,
                          onRules,
                        ),
                        action(
                          'home-history',
                          'Match history',
                          Icons.history_toggle_off,
                          onHistory,
                        ),
                        action(
                          'home-import',
                          'Import replay',
                          Icons.history,
                          onImport,
                        ),
                        action(
                          'home-settings',
                          'Settings',
                          Icons.settings_outlined,
                          onSettings,
                        ),
                        if (onP2p != null)
                          action(
                            'home-p2p',
                            'P2P multiplayer',
                            Icons.link,
                            onP2p!,
                          ),
                      ])
                        SizedBox(width: width, child: child),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
      return Material(
        key: const ValueKey('stone-home-page'),
        color: gameColor(context, const Color(0xff101e25)),
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemStatusBarContrastEnforced: false,
          ),
          child: landscape
              ? Row(
                  children: [
                    Expanded(child: SizedBox.expand(child: artwork)),
                    Expanded(
                      child: SafeArea(
                        child: Center(
                          child: SingleChildScrollView(child: menu),
                        ),
                      ),
                    ),
                  ],
                )
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: (box.maxHeight * .38).clamp(150.0, 330.0),
                        child: artwork,
                      ),
                      SafeArea(top: false, child: Center(child: menu)),
                    ],
                  ),
                ),
        ),
      );
    },
  );
}
