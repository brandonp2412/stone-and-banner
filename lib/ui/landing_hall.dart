import 'package:flutter/material.dart';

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
      final compactLandscape =
          box.maxWidth > box.maxHeight && box.maxHeight < 560;
      final artwork = Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/art/stone_banner_crest.jpg',
            fit: BoxFit.cover,
            semanticLabel: 'Original Stone & Banner emblem: a standing stone and gold banner',
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00101e25), Color(0xee101e25)],
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 22,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'A REALM OF YOUR OWN',
                  style: TextStyle(
                    color: Color(0xffefd6a3),
                    fontSize: 11,
                    letterSpacing: 2.5,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Raise a town.\nShape a realm.',
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xfffff0d0),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
      final menu = Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: compactLandscape ? 16 : 24,
            vertical: compactLandscape ? 8 : 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Stone & Banner',
                  style: TextStyle(
                    fontSize: compactLandscape ? 23 : 27,
                    fontWeight: FontWeight.w700,
                    color: gameColor(context, const Color(0xffefd6a3)),
                  ),
                ),
                SizedBox(height: compactLandscape ? 4 : 8),
                Text(
                  'Build, trade and defend your way to 15 Renown.',
                  style: TextStyle(
                    color: gameColor(context, const Color(0xffabbfc2)),
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: compactLandscape ? 10 : 20),
                if (onReconnect != null)
                  Semantics(
                    identifier: 'home-reconnect',
                    child: FilledButton.icon(
                      key: ValueKey('home-reconnect'),
                      onPressed: onReconnect,
                      icon: const Icon(Icons.link),
                      label: const Text('Reconnect to multiplayer'),
                    ),
                  ),
                if (onContinue != null) ...[
                  Semantics(
                    identifier: 'home-continue',
                    child: FilledButton.icon(
                      key: ValueKey('home-continue'),
                      onPressed: onContinue,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Continue saved match'),
                    ),
                  ),
                  SizedBox(height: compactLandscape ? 4 : 8),
                ],
                Semantics(
                  identifier: 'home-new-match',
                  child: FilledButton.tonalIcon(
                    key: ValueKey('home-new-match'),
                    onPressed: onNew,
                    icon: const Icon(Icons.add),
                    label: const Text('New local match'),
                  ),
                ),
                SizedBox(height: compactLandscape ? 4 : 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    Semantics(
                      identifier: 'home-rules',
                      child: TextButton.icon(
                        key: ValueKey('home-rules'),
                        onPressed: onRules,
                        icon: const Icon(Icons.menu_book_outlined, size: 18),
                        label: const Text('Learn the rules'),
                      ),
                    ),
                    if (onP2p != null)
                      Semantics(
                        identifier: 'home-p2p',
                        child: TextButton.icon(
                          key: ValueKey('home-p2p'),
                          onPressed: onP2p,
                          icon: const Icon(Icons.link, size: 18),
                          label: const Text('P2P multiplayer'),
                        ),
                      ),
                    Semantics(
                      identifier: 'home-multiplayer',
                      child: TextButton.icon(
                        key: ValueKey('home-multiplayer'),
                        onPressed: onLan,
                        icon: const Icon(Icons.groups_outlined, size: 18),
                        label: const Text('Host / join multiplayer'),
                      ),
                    ),
                    Semantics(
                      identifier: 'home-friends',
                      child: TextButton.icon(
                        key: ValueKey('home-friends'),
                        onPressed: onFriends,
                        icon: const Icon(Icons.people_outline, size: 18),
                        label: const Text('Friends'),
                      ),
                    ),
                    Semantics(
                      identifier: 'home-import',
                      child: TextButton.icon(
                        key: ValueKey('home-import'),
                        onPressed: onImport,
                        icon: const Icon(Icons.history, size: 18),
                        label: const Text('Import replay'),
                      ),
                    ),
                    Semantics(
                      identifier: 'home-history',
                      child: TextButton.icon(
                        key: ValueKey('home-history'),
                        onPressed: onHistory,
                        icon: const Icon(Icons.history_toggle_off, size: 18),
                        label: const Text('Match history'),
                      ),
                    ),
                    Tooltip(
                      message: 'Settings',
                      child: Semantics(
                        identifier: 'home-settings',
                        child: TextButton.icon(
                          key: ValueKey('home-settings'),
                          onPressed: onSettings,
                          icon: const Icon(Icons.settings_outlined, size: 18),
                          label: const Text('Settings'),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!compactLandscape) ...[
                  const SizedBox(height: 12),
                  Text(
                    'OFFLINE PLAY  ·  LOCAL BOTS  ·  3–6 SEATS',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.3,
                      color: gameColor(context, const Color(0xff8fa9ac)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
      final desktop = box.maxWidth >= 1200 && box.maxHeight >= 650;
      return Material(
        key: const ValueKey('stone-home-page'),
        color: gameColor(context, const Color(0xff101e25)),
        child: SafeArea(
          child: desktop
              ? Padding(
                  padding: const EdgeInsets.all(48),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: artwork,
                        ),
                      ),
                      const SizedBox(width: 48),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'WELCOME TO THE TABLE',
                                style: TextStyle(
                                  color: gameColor(
                                    context,
                                    const Color(0xff8fa9ac),
                                  ),
                                  letterSpacing: 2,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Expanded(child: menu),
                            Padding(
                              padding: EdgeInsets.all(24),
                              child: Row(
                                children: [
                                  Icon(Icons.save_outlined, size: 20),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Your match saves automatically on this device.',
                                      style: TextStyle(
                                        color: gameColor(
                                          context,
                                          const Color(0xffabbfc2),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : box.maxWidth > box.maxHeight
              ? Row(
                  children: [
                    Expanded(flex: 5, child: artwork),
                    Expanded(flex: 6, child: menu),
                  ],
                )
              : menu,
        ),
      );
    },
  );
}
