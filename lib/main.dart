import 'ui/menu_section.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'ui/app_update_settings.dart';
import 'ui/compact_layout.dart';
import 'ui/rules_page.dart';

import 'package:material_ui/material_ui.dart';

import 'ui/game_colors.dart';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/crash_logger.dart';
import 'package:stone_and_banner/logging.dart';

import 'engine/ai_turn_coordinator.dart';
import 'engine/turn_undo.dart';
import 'engine/cards.dart';
import 'engine/card_destruction.dart';
import 'engine/heuristic_ai.dart';
import 'engine/match.dart';
import 'engine/world_seed.dart';
import 'app_data_transfer.dart';
import 'match_archive.dart';
import 'ui/match_history.dart';
import 'replay_codes.dart';
import 'ui/match_screen.dart';
import 'ui/game_notice.dart';
import 'ui/resource_icon.dart';
import 'ui/p2p_room_page.dart';
import 'ui/friends_page.dart';
import 'ui/player_name_dialog.dart';
import 'network/p2p_transport.dart';
import 'network/p2p_links.dart';
import 'network/friends.dart';
import 'network/web_app.dart';

import 'ui/landing_hall.dart';

import 'ui/replay_import_dialog.dart';
import 'ui/text_cache.dart';

part 'app_setup.dart';
part 'app_settings.dart';
part 'app_local_storage.dart';

MatchEvent? _chooseComputerEvent(
  (MatchState, BotDifficulty, bool, Set<int>) input,
) => HeuristicAi(
  difficulty: input.$2,
  trades: input.$3,
  humanSeats: input.$4,
).choose(input.$1);

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      talker.info('Starting Stone & Banner');
      await CrashLogger.install();
      // Follow the device's orientation, including portrait on phones.
      if (!kIsWeb) {
        await SystemChrome.setPreferredOrientations([]);
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        );
      }
      registerResourceIconLicenses();
      await restoreResourceIconStyle();
      await P2pRoomPage.restoreHostSeats();
      await loadResourceIconPack(resourceIconStyle.value);
      var initialInvites = const <String>[];
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          initialInvites =
              await const MethodChannel('stone_and_banner/invitations')
                  .invokeListMethod<String>('takePending') ??
              const <String>[];
        } on MissingPluginException {
          // The app can still start without the native bridge.
        }
      }
      runApp(StoneBannerApp(initialAndroidInvites: initialInvites));
      // Web fetches fallback fonts over the network; only native apps prewarm.
      if (!kIsWeb) prewarmFallbackGlyphs();
    },
    (error, stack) =>
        CrashLogger.instance?.record(error, stack, context: 'zone'),
  );
}

enum Page { home, board, rules, setup }

class StoneBannerApp extends StatefulWidget {
  const StoneBannerApp({
    super.key,
    this.worldSeedFactory = randomWorldSeed,
    this.randomizeTurnOrder = true,
    this.aiDecisionForTest,
    this.initialAndroidInvites = const [],
    this.friends,
  });

  /// The player's friends and invitations; the app makes its own if null.
  final FriendsController? friends;

  /// Production games get a fresh seed; tests may supply a fixed seed.
  final int Function() worldSeedFactory;
  final List<String> initialAndroidInvites;

  /// Disable for deterministic widget fixtures; live games randomize seats.
  final bool randomizeTurnOrder;
  @visibleForTesting
  final AiDecision? aiDecisionForTest;

  @override
  State<StoneBannerApp> createState() => _StoneBannerAppState();
}

class _StoneBannerAppState extends State<StoneBannerApp>
    with WidgetsBindingObserver {
  void _updateView(VoidCallback update) => setState(update);

  static const _androidInvitations = MethodChannel(
    'stone_and_banner/invitations',
  );
  bool _drainingInvitations = false;
  bool _receivedAndroidInvite = false;

  bool get _supportsAndroidInvites =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _drainAndroidInvites({List<String>? initial}) async {
    if (_drainingInvitations || !mounted) return;
    _drainingInvitations = true;
    try {
      while (mounted) {
        final links =
            initial ??
            await _androidInvitations.invokeListMethod<String>('takePending');
        initial = null;
        if (links == null || links.isEmpty) break;
        for (final link in links) {
          if (!mounted) return;
          final profile = Uri.tryParse(link)?.queryParameters['profile'];
          if (validProfileToken(profile)) {
            unawaited(_offerProfile(profile!));
            continue;
          }
          final Map<String, dynamic> invite;
          try {
            invite = P2pLinks.parse(link);
          } on Object {
            fail('Invalid multiplayer invitation.');
            continue;
          }
          _receivedAndroidInvite = true;
          if (_navigatorKey.currentState == null) {
            await WidgetsBinding.instance.endOfFrame;
          }
          if (!mounted) return;
          if (await P2pRoomPage.deliverAndroidInvite(link)) continue;
          if (!mounted) return;
          if (_friends.roomActive || invite['type'] == 'answer') {
            fail(
              'Open the original host lobby before using a response, or leave the current room first.',
            );
            continue;
          }
          _pauseAi();
          _navigatorKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => P2pRoomPage(
                enableSignalling: true,
                friends: _friends,
                initialInviteLink: link,
              ),
            ),
          );
          // Let the new lobby register its warm-link handler.
          await WidgetsBinding.instance.endOfFrame;
        }
      }
    } on MissingPluginException {
      // Widget tests and non-Android platforms have no native bridge.
    } finally {
      _drainingInvitations = false;
    }
  }

  bool _dismissedInitialP2pLink = false;
  late final bool _hasInitialP2pLink = P2pTransport.initialLink() != null;
  static const _setupKey = 'stone_banner_setup_v1';
  bool _setupEdited = false;
  bool _restoringSetup = false;
  static const _savedMatchKey = 'stone_banner_local_replay_v1';
  static const _savedSessionKey = 'stone_banner_local_session_v2';
  late final AiTurnCoordinator ai;
  Set<int> aiSeats = <int>{};
  Set<int> savedAiSeats = <int>{};
  BotDifficulty botDifficulty = BotDifficulty.hard;
  BotDifficulty matchBotDifficulty = BotDifficulty.hard;
  BotDifficulty savedBotDifficulty = BotDifficulty.hard;
  bool computerOpponents = false;
  int aiOpponentCount = 2; // Solo play by default when Vs bots is chosen.

  int get humanSeats => seats - (computerOpponents ? aiOpponentCount : 0);
  bool get soloHumanVsAi => computerOpponents && humanSeats == 1;
  bool get oneHumanMatch =>
      match != null &&
      aiSeats.isNotEmpty &&
      match!.players.length - aiSeats.length == 1;
  bool _foreground = true;
  bool pauseInBackground = true;
  ThemeMode themeMode = ThemeMode.dark;
  double aiDelaySeconds = 2.4;
  bool get _canRun => _foreground || !pauseInBackground;
  int aiMoveCount = 0;
  String? aiError;
  Timer? _aiRecoveryTimer;
  Timer? _localTradeGraceTimer;
  int? _localTradeOfferId;
  int? _localTradeExpiredId;
  bool _fastForwardingBots = false;
  bool autoSkipBots = false;
  // While skipping, incidental app rebuilds must also use the last published
  // snapshot rather than revealing an arbitrary intermediate computer move.
  MatchState? _skipDisplayState;
  final _destructionPause = DestructionPause();
  CardDestruction? _cardDestruction;
  // A computer answering a human's offer is not a computer turn.
  // Keep the normal presentation interval and visible trade feedback.
  bool get _skippingBots =>
      _fastForwardingBots ||
      (autoSkipBots &&
          aiActing &&
          aiSeats.contains(match?.actingSeat) &&
          !_botOfferForHuman(match));

  /// A computer's standing offer that a person here can answer. Skipping
  /// bot turns stops for it, so the offer is seen and can be answered.
  bool _botOfferForHuman(MatchState? s) =>
      s != null &&
      s.phase == MatchPhase.actions &&
      s.tactical == null &&
      aiSeats.contains(s.active) &&
      s.offers.any(
        (o) =>
            o.proposer == s.active &&
            o.id != _localTradeExpiredId &&
            List.generate(
              s.players.length,
              (seat) => seat,
            ).any((seat) => !aiSeats.contains(seat) && o.canRespond(seat)),
      );
  void _setAutoSkipBots(bool value) {
    setState(() {
      autoSkipBots = value;
      _skipDisplayState = null;
    });
    _syncAi();
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setBool('autoSkipBots', value),
      ),
    );
  }

  int _localAiFailedVersion = -1;
  int _localAiFailures = 0;

  bool _waitingOnLocalTrade(MatchState state) {
    final offer =
        state.phase == MatchPhase.actions &&
            state.tactical == null &&
            aiSeats.contains(state.active)
        ? state.offers
              .where(
                (o) =>
                    o.proposer == state.active &&
                    List.generate(state.players.length, (seat) => seat).any(
                      (seat) => !aiSeats.contains(seat) && o.canRespond(seat),
                    ),
              )
              .firstOrNull
        : null;
    if (offer == null || _skippingBots) {
      _localTradeGraceTimer?.cancel();
      _localTradeGraceTimer = null;
      _localTradeOfferId = null;
      return false;
    }
    if (_localTradeExpiredId == offer.id) return false;
    if (_localTradeOfferId != offer.id) {
      _localTradeGraceTimer?.cancel();
      _localTradeOfferId = offer.id;
      _localTradeGraceTimer = Timer(const Duration(seconds: 30), () {
        if (!mounted) return;
        _localTradeExpiredId = offer.id;
        _syncAi();
      });
    }
    return true;
  }

  void _onLocalAiFailure(Object error) {
    if (!mounted) return;
    final state = match;
    if (state == null) return;
    if (_localAiFailedVersion != state.events.length) {
      _localAiFailedVersion = state.events.length;
      _localAiFailures = 0;
    }
    _localAiFailures++;
    setState(() => aiError = '$error');
    _aiRecoveryTimer?.cancel();
    _aiRecoveryTimer = Timer(const Duration(milliseconds: 400), () {
      _aiRecoveryTimer = null;
      if (!mounted || match == null || page != Page.board) return;
      final current = match!;
      final seat = AiTurnCoordinator.actingSeat(current, aiSeats.contains);
      if (!aiSeats.contains(seat)) return;
      if (_localAiFailures < 3) {
        setState(() => aiError = null);
        _syncAi();
        return;
      }
      final offer = seat != current.actingSeat
          ? current.offers
                .where(
                  (o) => o.proposer == current.active && o.canRespond(seat),
                )
                .firstOrNull
          : null;
      final fallback = offer != null
          ? RespondTrade(seat, false, offerId: offer.id)
          : MatchEngine.idleEvent(current);
      if (fallback == null) return;
      try {
        final next = MatchEngine.apply(current, fallback);
        setState(() => aiError = null);
        if (_commitAi(current, next)) _localAiFailures = 0;
      } on Object {
        // Preserve state if even the authoritative idle action is rejected.
      }
    });
  }

  bool get aiActing {
    final s = match;
    return s != null &&
        s.phase != MatchPhase.finished &&
        aiSeats.contains(AiTurnCoordinator.actingSeat(s, aiSeats.contains));
  }

  void _fastForwardBots() {
    if (!aiActing) return;
    setState(() => _fastForwardingBots = true);
    _syncAi();
  }

  void _syncAi() {
    if (!aiActing || page != Page.board) _fastForwardingBots = false;
    if (page != Page.board || _cardDestruction?.seed != match?.seed) {
      _destructionPause.cancel();
      _cardDestruction = null;
    }
    if (!_skippingBots || page != Page.board) _skipDisplayState = null;
    if (mounted &&
        _canRun &&
        page == Page.board &&
        !_friends.roomActive &&
        !handoff &&
        aiError == null &&
        !_destructionPause.active &&
        aiActing &&
        !_waitingOnLocalTrade(match!)) {
      if (_skippingBots) {
        ai.fastForward();
      } else {
        ai.stopFastForward();
      }
      ai.resume();
    } else {
      _pauseAi();
    }
  }

  bool _commitAi(MatchState expected, MatchState next) {
    if (!mounted ||
        !_canRun ||
        page != Page.board ||
        handoff ||
        !identical(match, expected) ||
        !aiActing) {
      return false;
    }
    final oldOwner = expected.actingSeat;
    final nextOwner = next.actingSeat;
    final rollAfterSkip =
        _fastForwardingBots &&
        oneHumanMatch &&
        next.phase == MatchPhase.roll &&
        next.tactical == null &&
        !aiSeats.contains(nextOwner) &&
        // Loaded Dice can only be played before the roll, so leave its holder
        // to roll for themselves.
        !next.current.cards.any(
          (card) => card.definition.power == CardPower.setRoll,
        );
    // Auto-skip publishes once at the human handoff, not once per bot.
    // Keep setup and manual fast-forward's existing boundary behavior.
    // The reducer, saves and AI still consume every legal event.
    final batchBotTurns =
        autoSkipBots &&
        expected.phase != MatchPhase.setupVillage &&
        expected.phase != MatchPhase.setupRoad &&
        next.phase != MatchPhase.setupVillage &&
        next.phase != MatchPhase.setupRoad;
    final destruction = CardDestruction.between(expected, next);
    final hiddenIntermediate =
        destruction == null &&
        _skippingBots &&
        !_botOfferForHuman(next) &&
        aiSeats.contains(expected.active) &&
        aiSeats.contains(next.active) &&
        aiSeats.contains(nextOwner) &&
        (batchBotTurns ||
            (expected.active == next.active &&
                expected.turnSerial == next.turnSerial &&
                expected.invasions == next.invasions)) &&
        next.phase != MatchPhase.finished &&
        next.pendingDiscards.keys.every(aiSeats.contains) &&
        (next.tactical == null || aiSeats.contains(next.tactical!.responder));
    void advance() {
      match = next;
      aiMoveCount++;
      handoff =
          oldOwner != nextOwner &&
          !aiSeats.contains(nextOwner) &&
          !oneHumanMatch;
    }

    if (destruction != null) _presentDestruction(destruction);
    if (hiddenIntermediate) {
      if (batchBotTurns) _skipDisplayState ??= expected;
      advance();
    } else {
      setState(() {
        _skipDisplayState = null;
        advance();
      });
    }
    _save(next, previous: expected, batch: _skippingBots && aiActing);
    _syncAi();
    if (rollAfterSkip) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_canRun ||
            page != Page.board ||
            handoff ||
            !identical(match, next)) {
          return;
        }
        final (a, b) = MatchEngine.expectedDice(next);
        dispatch(RollDice(a, b));
      });
    }
    return true;
  }

  void _presentDestruction(CardDestruction destruction) {
    _skipDisplayState = null;
    _cardDestruction = destruction;
    _destructionPause.start(
      () {
        if (!mounted) return;
        setState(() => _cardDestruction = null);
        _syncAi();
      },
      duration: CardDestruction.durationFor(
        personal: !aiSeats.contains(destruction.owner),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _friends.setForeground(
      kIsWeb || _foreground || state == AppLifecycleState.inactive,
      visible: state == AppLifecycleState.resumed,
    );
    _syncAi();
  }

  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final _friends = widget.friends ?? FriendsController();
  bool _inviteDialogOpen = false;

  void _joinFriend(FriendInvite invite) {
    if (!mounted || _friends.roomActive || invite.expired) return;
    _pauseAi();
    _navigatorKey.currentState
        ?.push(
          MaterialPageRoute<void>(
            builder: (_) => P2pRoomPage(
              enableSignalling: _friends.networkEnabled,
              friends: _friends,
              initialRoomKey: invite.roomKey,
            ),
          ),
        )
        .then((_) {
          // Leaving may have cleared the recoverable seat shown on the home page.
          if (mounted) setState(() {});
        });
  }

  /// Invite from the Friends page: host a lobby; the invite is sent as soon
  /// as it is online, even if this device is still offline right now.
  Future<void> _inviteToNewLobby(FriendContact friend) async {
    if (_friends.roomActive) {
      messengerKey.currentState?.showSnackBar(
        GameNotice.snackBar(
          context,
          'Open your lobby to invite ${friend.name}',
        ),
      );
      return;
    }
    await _friends.queueInvite(friend);
    if (!mounted) return;
    _pauseAi();
    final navigator = _navigatorKey.currentState;
    navigator?.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => P2pRoomPage(
          enableSignalling: true,
          friends: _friends,
          autoHost: true,
        ),
      ),
    );
  }

  /// Join pressed on the brief notice shown for an invitation that came while
  /// a room or another invitation was open.
  Future<void> _joinFromNotice(FriendInvite invite) async {
    messengerKey.currentState?.hideCurrentSnackBar();
    if (!mounted || invite.expired) return;
    if (_inviteDialogOpen) {
      // The earlier invitation stays under Invitations on the Friends page.
      _navigatorKey.currentState?.pop();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    await _friends.joinLeavingRoom(invite);
  }

  Future<void> _showFriendInvite(FriendInvite invite) async {
    if (!mounted || invite.expired) return;
    if (_friends.roomActive || _inviteDialogOpen) {
      messengerKey.currentState?.showSnackBar(
        GameNotice.snackBar(
          this.context,
          '${invite.name} invited you',
          duration: const Duration(seconds: 10),
          action: Semantics(
            identifier: 'friend-invite-notice-join',
            child: TextButton(
              key: const ValueKey('friend-invite-notice-join'),
              onPressed: () => unawaited(_joinFromNotice(invite)),
              child: const Text('Join'),
            ),
          ),
        ),
      );
      return;
    }
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    _inviteDialogOpen = true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => CompactAlertDialog(
        title: Text('${invite.name} invited you'),
        content: const Text('Join their multiplayer lobby?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Decline'),
          ),
          Semantics(
            identifier: 'friend-invite-join',
            child: FilledButton(
              key: ValueKey('friend-invite-join'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Join'),
            ),
          ),
        ],
      ),
    );
    _inviteDialogOpen = false;
    if (!mounted) return;
    if (accepted == true) {
      _friends.join(invite);
    } else if (accepted == false) {
      _friends.dismiss(invite);
    }
  }

  /// Opened with a profile link from another browser or device (often a
  /// Facebook or Messenger in-app browser): offer to continue as that player.
  Future<void> _offerProfile(String token) async {
    if (!validProfileToken(token)) return;
    final carried = kIsWeb && WebApp.inAppBrowser;
    // An in-app browser keeps its own link in the address; others drop it.
    if (!carried) WebApp.setProfileParam(null);
    await _friends.initialize();
    ProfilePreview? preview;
    try {
      preview = await _friends.peekProfile(token);
    } on Object {
      if (!carried) {
        fail('Could not open that profile link. Check your connection.');
      }
      return;
    }
    if (!mounted || preview?.id == _friends.id) return;
    if (preview == null) {
      if (!carried) {
        fail(
          'That profile link expired or was already used. Make a new one from Friends on your other device.',
        );
      }
      return;
    }
    if (_navigatorKey.currentContext == null) {
      await WidgetsBinding.instance.endOfFrame;
    }
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final name = preview.name;
    final friendCount = switch (preview.friends) {
      0 => 'your profile',
      1 => 'your profile and 1 friend',
      final n => 'your profile and $n friends',
    };
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => CompactAlertDialog(
        title: Text(
          name == null ? 'Continue your profile?' : 'Continue as $name?',
        ),
        content: Text(
          'This brings $friendCount from your other browser or device, so friends can keep inviting you.'
          '${_friends.contacts.isEmpty ? '' : ' Friends you added here are kept.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not me'),
          ),
          Semantics(
            identifier: 'profile-continue',
            child: FilledButton(
              key: const ValueKey('profile-continue'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      await _friends.adoptProfile(token);
      if (!mounted) return;
      messengerKey.currentState?.showSnackBar(
        GameNotice.snackBar(
          this.context,
          name == null ? 'Profile moved here' : 'Welcome back, $name',
        ),
      );
    } on StateError catch (error) {
      fail(error.message);
    } on Object {
      fail('Could not move the profile. Check your connection.');
    }
  }

  String? savedReplay;
  DateTime? _matchStartedAt;
  DateTime? _matchFinishedAt;
  Future<void> _saveTail = Future<void>.value();
  Timer? _fastForwardSaveTimer;
  MatchState? _fastForwardCheckpoint;
  final _debugEventsToSave = <(MatchState, MatchState)>[];

  void _pauseAi() {
    ai.pause();
    _fastForwardSaveTimer?.cancel();
    _flushFastForwardSave();
  }

  void _flushFastForwardSave() {
    _fastForwardSaveTimer = null;
    if (_fastForwardCheckpoint case final checkpoint?) {
      _fastForwardCheckpoint = null;
      _writeSave(checkpoint);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _friends.onInvite = (invite) => unawaited(_showFriendInvite(invite));
    _friends.onJoin = _joinFriend;
    if (friendsAvailable) {
      unawaited(_friends.initialize());
      if (kIsWeb) WebApp.onNotificationInvite(_friends.openNotificationInvite);
      final profileToken = kIsWeb ? WebApp.profileParam : null;
      if (profileToken != null) unawaited(_offerProfile(profileToken));
    }
    ai = AiTurnCoordinator(
      read: () => match,
      commit: _commitAi,
      isComputerSeat: (seat) => aiSeats.contains(seat),
      difficulty: () => matchBotDifficulty,
      trades: () => !autoSkipBots,
      // Give each committed computer action room for its on-screen animation.
      delay: const Duration(milliseconds: 2400),
      humanOfferDelay: const Duration(milliseconds: 800),
      decide:
          widget.aiDecisionForTest ??
          (state) => compute(_chooseComputerEvent, (
            state,
            matchBotDifficulty,
            !autoSkipBots,
            ai.humanSeats(state),
          )),
      onError: _onLocalAiFailure,
    );
    for (final name in names) {
      name.addListener(_saveSetup);
    }
    if (_supportsAndroidInvites) {
      _androidInvitations.setMethodCallHandler((call) async {
        if (call.method == 'available') await _drainAndroidInvites();
      });
      _receivedAndroidInvite = widget.initialAndroidInvites.any(
        (link) => link.contains('#p2p='),
      );
      unawaited(
        _drainAndroidInvites(
          initial: widget.initialAndroidInvites.isEmpty
              ? null
              : widget.initialAndroidInvites,
        ),
      );
    }
    unawaited(_loadSaved());
  }

  void resume({bool automatic = false}) {
    final replay = savedReplay;
    if (replay == null) return;
    try {
      final loaded = MatchEngine.importReplay(replay);
      final computerSeats = savedAiSeats
          .where((s) => s > 0 && s < loaded.players.length)
          .toSet();
      // Shared-device games need an explicit choice of who is resuming.
      // Otherwise an old local save opens a privacy handoff on every launch.
      if (automatic && computerSeats.length != loaded.players.length - 1) {
        return;
      }
      _pauseAi();
      setState(() {
        match = loaded;
        aiSeats = computerSeats;
        matchBotDifficulty = savedBotDifficulty;
        aiMoveCount = 0;
        aiError = null;
        page = Page.board;
        handoff =
            !aiSeats.contains(loaded.actingSeat) &&
            !(aiSeats.length == loaded.players.length - 1);
      });
      _syncAi();
    } on Object {
      fail('Saved replay is invalid. Try importing a backup code.');
    }
  }

  Page page = Page.home;
  MatchState? match;

  /// Hot-seat privacy screen between human players.
  bool get handoff => _handoff;
  set handoff(bool value) {
    if (value && !_handoff) {
      // Each handoff gives the next player a fresh board, built offstage one
      // frame after the handoff screen appears, so revealing it is cheap.
      _handoffGeneration++;
      _boardPrebuilt = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _handoff && !_boardPrebuilt) {
          setState(() => _boardPrebuilt = true);
        }
      });
    } else if (!value && _handoff) {
      _revealedEvents = match?.events.length;
    }
    _handoff = value;
  }

  bool _handoff = false;
  int _handoffGeneration = 0;
  bool _boardPrebuilt = false;
  int? _revealedEvents;
  int seats = 3;
  final names = [
    for (var i = 1; i <= 6; i++) TextEditingController(text: 'Player $i'),
  ];

  @override
  void dispose() {
    if (_supportsAndroidInvites) _androidInvitations.setMethodCallHandler(null);
    _destructionPause.cancel();
    _pauseAi();
    _friends.dispose();
    _aiRecoveryTimer?.cancel();
    _localTradeGraceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final n in names) {
      n.dispose();
    }
    super.dispose();
  }

  void fail(String text) {
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(GameNotice.snackBar(context, text));
  }

  Future<void> confirmStart(BuildContext dialogContext) async {
    final humanNames = [
      for (var i = 0; i < humanSeats; i++) names[i].text.trim(),
    ];
    if (humanNames.any((name) => name.isEmpty)) {
      fail('Enter a name for each human player.');
      return;
    }
    if (humanNames.map((name) => name.toLowerCase()).toSet().length !=
        humanNames.length) {
      fail('Give each human player a different name.');
      return;
    }
    if (savedReplay != null &&
        MatchEngine.importReplay(savedReplay!).phase != MatchPhase.finished) {
      final replace = await showDialog<bool>(
        context: dialogContext,
        builder: (context) => CompactAlertDialog(
          title: const Text('Replace saved match?'),
          content: const Text(
            'Starting a new match replaces the match stored on this device. '
            'Copy its replay first if you want to keep it.',
          ),
          actions: [
            Semantics(
              identifier: 'setup-keep-saved',
              child: TextButton(
                key: ValueKey('setup-keep-saved'),
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep saved match'),
              ),
            ),
            Semantics(
              identifier: 'setup-confirm-replace',
              child: FilledButton(
                key: ValueKey('setup-confirm-replace'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Start new match'),
              ),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }
    start();
  }

  void start() {
    try {
      _archiveReplacedMatch();
      final firstComputer = humanSeats;
      final botNames = [
        "Rowan",
        "Elara",
        "Cedric",
        "Mira",
        "Oswin",
        "Tamsin",
        "Alden",
        "Briar",
        "Bob",
        "Alice",
        "Dave",
        "Sue",
        "Sam",
        "Pat",
      ]..shuffle(math.Random());
      final s = MatchEngine.newGame(
        [
          for (var i = 0; i < seats; i++)
            i >= firstComputer
                ? botNames[i - firstComputer]
                : names[i].text.trim(),
        ],
        widget.worldSeedFactory(),
        cardDeckVersion: StrategyCards.currentVersion,
        turnOrder: widget.randomizeTurnOrder
            ? (List.generate(seats, (i) => i)..shuffle(math.Random()))
            : null,
      );
      _pauseAi();
      setState(() {
        match = s;
        matchBotDifficulty = botDifficulty;
        aiSeats = computerOpponents
            ? {for (var i = firstComputer; i < seats; i++) i}
            : <int>{};
        aiMoveCount = 0;
        aiError = null;
        page = Page.board;
        handoff = !soloHumanVsAi;
      });
      _matchStartedAt = DateTime.now().toUtc();
      _matchFinishedAt = null;
      _save(s);
      _syncAi();
    } on StateError catch (e) {
      fail(e.message);
    }
  }

  void _playAgain() {
    final prior = match;
    if (prior == null || prior.phase != MatchPhase.finished) return;
    try {
      final count = prior.players.length;
      final next = MatchEngine.newGame(
        [for (final player in prior.players) player.id],
        widget.worldSeedFactory(),
        cardDeckVersion: prior.cardDeckVersion,
        balance: prior.balance,
        raidInterval: prior.raidInterval,
        turnOrder: widget.randomizeTurnOrder
            ? (List.generate(count, (i) => i)..shuffle(math.Random()))
            : null,
      );
      _pauseAi();
      _archiveReplacedMatch();
      _aiRecoveryTimer?.cancel();
      _localTradeGraceTimer?.cancel();
      _localTradeGraceTimer = null;
      _localTradeOfferId = null;
      _localTradeExpiredId = null;
      _localAiFailedVersion = -1;
      _localAiFailures = 0;
      _fastForwardingBots = false;
      setState(() {
        match = next;
        aiMoveCount = 0;
        aiError = null;
        page = Page.board;
        handoff = !oneHumanMatch;
      });
      _matchStartedAt = DateTime.now().toUtc();
      _matchFinishedAt = null;
      _save(next);
      _syncAi();
    } on StateError catch (error) {
      fail(error.message);
    }
  }

  Future<void> _showMatchActions(BuildContext parentContext) async {
    _pauseAi();
    await showDialog<void>(
      context: parentContext,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Return to board',
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Text(
                      'Actions',
                      style: Theme.of(dialogContext).textTheme.titleMedium,
                    ),
                  ],
                ),
                Row(
                  children: [
                    for (final entry in [
                      ('Rules', Page.rules, Icons.menu_book),
                      ('Home', Page.home, Icons.home_outlined),
                    ])
                      Expanded(
                        child: TextButton.icon(
                          key: ValueKey('handoff-menu-${entry.$2.name}'),
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            setState(() => page = entry.$2);
                          },
                          icon: Icon(entry.$3),
                          label: Text(entry.$1),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) _syncAi();
  }

  final _turnUndo = TurnUndo();

  void _undoMove() {
    final current = match;
    if (current == null ||
        page != Page.board ||
        handoff ||
        aiActing ||
        aiSeats.contains(current.actingSeat)) {
      return;
    }
    final previous = _turnUndo.take(current);
    if (previous == null) return;
    setState(() => match = previous);
    _save(previous);
    _syncAi();
  }

  void dispatch(MatchEvent event) {
    if (page != Page.board || handoff || match == null) return;
    final previous = match!;
    // Replying to an outstanding computer offer is not a turn-owner action.
    // A human must be able to accept/decline/counter during the bot's turn.
    bool eligibleTradeRecipient(int seat, int? offerId) =>
        !aiSeats.contains(seat) &&
        previous.offers.any(
          (offer) =>
              offer.proposer == previous.active &&
              (offerId == null || offer.id == offerId) &&
              offer.canRespond(seat),
        );
    final humanTradeReply = switch (true) {
      _ when event is RespondTrade => eligibleTradeRecipient(
        event.player,
        event.offerId,
      ),
      _ =>
        event is ProposeTrade && event.counterOf != null
            ? eligibleTradeRecipient(
                event.counterActor ??
                    (previous.offers
                            .where((o) => o.id == event.counterOf)
                            .firstOrNull
                            ?.target ??
                        -1),
                event.counterOf,
              )
            : false,
    };
    if (aiActing && !humanTradeReply) return;
    if (aiSeats.contains(previous.actingSeat) && !humanTradeReply) return;
    try {
      final next = MatchEngine.apply(previous, event);
      _turnUndo.record(previous, next, event);
      final destruction = CardDestruction.between(previous, next);
      if (destruction != null) _presentDestruction(destruction);
      final oldOwner = previous.actingSeat;
      final nextOwner = next.actingSeat;
      setState(() {
        handoff =
            oldOwner != nextOwner &&
            !aiSeats.contains(nextOwner) &&
            !oneHumanMatch;
        match = next;
      });
      _save(next, previous: previous);
      _syncAi();
    } on StateError catch (error) {
      fail(error.message);
    }
  }

  Future<void> importMatch(BuildContext dialogContext) async {
    final raw = await showDialog<String>(
      context: dialogContext,
      builder: (context) => const ReplayImportDialog(),
    );
    if (raw == null || !mounted || !dialogContext.mounted) return;
    try {
      final loaded = MatchEngine.importReplay(ReplayCodes.expand(raw));
      if (savedReplay != null &&
          MatchEngine.importReplay(savedReplay!).phase != MatchPhase.finished) {
        final replace = await showDialog<bool>(
          context: dialogContext,
          builder: (context) => CompactAlertDialog(
            title: const Text('Replace saved match?'),
            content: const Text(
              'Importing replaces the match saved on this device. '
              'Copy its replay first if you want to keep it. '
              'Imported replays continue in hot-seat mode; computer seats are not included in share codes.',
            ),
            actions: [
              Semantics(
                identifier: 'setup-keep-saved',
                child: TextButton(
                  key: ValueKey('setup-keep-saved'),
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Keep saved match'),
                ),
              ),
              FilledButton(
                key: ValueKey('replay-confirm-replace'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Import and replace'),
              ),
            ],
          ),
        );
        if (!mounted || replace != true) return;
      }
      _pauseAi();
      _archiveReplacedMatch();
      setState(() {
        match = loaded;
        aiSeats = <int>{};
        aiMoveCount = 0;
        aiError = null;
        page = Page.board;
        handoff = true;
      });
      _matchStartedAt = null;
      _matchFinishedAt = null;
      _save(loaded);
    } on Object {
      // A code may contain private hands. Never echo it in a visible error.
      fail('Invalid replay code. Check the text and try again.');
    }
  }

  bool _exitMatchPromptOpen = false;

  Future<void> _backFromPage(BuildContext context) async {
    if (kIsWeb &&
        page == Page.board &&
        match != null &&
        match!.phase != MatchPhase.finished) {
      if (_exitMatchPromptOpen) return;
      _exitMatchPromptOpen = true;
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => CompactAlertDialog(
          title: const Text('Leave match?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Stay in match'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Leave match'),
            ),
          ],
        ),
      );
      _exitMatchPromptOpen = false;
      if (!mounted || leave != true) return;
    }
    _pauseAi();
    setState(() => page = Page.home);
  }

  // Theme construction generates tonal palettes. Reuse them as the match
  // controller rebuilds for moves and seat handoffs.
  // NotoSans is bundled. Linux Material type otherwise names five system
  // fallback families, and fontconfig resolves them for every new text style,
  // dropping frames the first time each weight appears. Missing symbols still
  // use the platform's default fallback.
  static const _noFamilyFallback = <String>[];
  late final _lightTheme = ThemeData(
    useMaterial3: true,
    fontFamily: 'NotoSans',
    fontFamilyFallback: _noFamilyFallback,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff806334)),
    chipTheme: ChipThemeData(
      selectedColor: const Color(0xfff2d3a0),
      secondarySelectedColor: const Color(0xfff2d3a0),
      side: const BorderSide(color: Color(0xff9a8466)),
      secondaryLabelStyle: const TextStyle(
        fontWeight: FontWeight.w700,
        color: Color(0xff2a1d08),
      ),
    ),
  );
  late final _darkTheme = ThemeData(
    useMaterial3: true,
    fontFamily: 'NotoSans',
    fontFamilyFallback: _noFamilyFallback,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xffe7bf7b),
      brightness: Brightness.dark,
      surface: const Color(0xff192529),
    ),
  );

  /// Keeps the next player's board out of sight, input, focus, semantics and
  /// animation behind the handoff screen. The same widget types wrap the
  /// board when revealed, so revealing it does not rebuild it.
  Widget _handoffBoard({required bool hidden, required Widget child}) =>
      Offstage(
        offstage: hidden,
        child: TickerMode(
          enabled: !hidden,
          child: ExcludeFocus(excluding: hidden, child: child),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final frozen = _skipDisplayState;
    final current =
        _skippingBots &&
            page == Page.board &&
            frozen != null &&
            frozen.seed == match?.seed &&
            frozen.events.length <= match!.events.length
        ? frozen
        : match;
    final recoveryRoomKey = P2pTransport.recoverableGuest()?['key'];
    return MaterialApp(
      title: 'Stone & Banner',
      scaffoldMessengerKey: messengerKey,
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: themeMode,
      home: switch (true) {
        _ when kIsWeb && !_dismissedInitialP2pLink && _hasInitialP2pLink =>
          P2pRoomPage(
            enableSignalling: true,
            friends: _friends,
            onExitToHome: () {
              P2pTransport.dismissInitialLink();
              setState(() => _dismissedInitialP2pLink = true);
            },
          ),
        _ => Builder(
          builder: (context) => PopScope(
            canPop: page == Page.home,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) unawaited(_backFromPage(context));
            },
            child: Focus(
              autofocus: true,
              skipTraversal: true,
              onKeyEvent: (_, event) {
                final focusedContext =
                    FocusManager.instance.primaryFocus?.context;
                final editingText =
                    focusedContext?.widget is EditableText ||
                    focusedContext
                            ?.findAncestorWidgetOfExactType<EditableText>() !=
                        null;
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.space &&
                    aiActing &&
                    !autoSkipBots &&
                    page == Page.board &&
                    Navigator.of(context).canPop() == false &&
                    !editingText) {
                  _fastForwardBots();
                  return KeyEventResult.handled;
                }
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape &&
                    !editingText &&
                    (page != Page.home || Navigator.of(context).canPop())) {
                  Navigator.of(context).maybePop();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Scaffold(
                appBar: switch (true) {
                  _
                      when page == Page.board ||
                          MediaQuery.sizeOf(context).width < 900 =>
                    null,
                  _ => AppBar(
                    actions: [
                      if (page != Page.home)
                        IconButton(
                          tooltip: 'Settings',
                          icon: const Icon(Icons.settings),
                          onPressed: () => _showSettings(context),
                        ),
                    ],
                    toolbarHeight: 48,
                    centerTitle: false,
                    leading: page == Page.home
                        ? const Icon(Icons.flag_outlined)
                        : IconButton(
                            key: ValueKey('page-back'),
                            tooltip: 'Back to Home',
                            onPressed: () {
                              _pauseAi();
                              setState(() => page = Page.home);
                            },
                            icon: const Icon(Icons.arrow_back),
                          ),
                    title: const Text(
                      'STONE & BANNER',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.5,
                      ),
                    ),
                  ),
                },
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    switch (page) {
                      Page.home => LandingHall(
                        onSettings: () => _showSettings(context),
                        onNew: () => setState(() => page = Page.setup),
                        onContinue: savedReplay == null ? null : resume,
                        onReconnect: recoveryRoomKey == null
                            ? null
                            : () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => P2pRoomPage(
                                      enableSignalling: true,
                                      friends: _friends,
                                      initialRoomKey: recoveryRoomKey,
                                    ),
                                  ),
                                );
                                if (mounted) setState(() {});
                              },
                        onRules: () => setState(() => page = Page.rules),
                        onImport: () => importMatch(context),
                        onHistory: () => _showMatchHistory(context),
                        // Use one interoperable transport at the primary
                        // entry point on Android, Linux and web.
                        onP2p: null,
                        onFriends: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FriendsPage(
                              controller: _friends,
                              onStartLobby: (friend) =>
                                  unawaited(_inviteToNewLobby(friend)),
                            ),
                          ),
                        ),
                        onLan: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => P2pRoomPage(
                              enableSignalling: true,
                              friends: _friends,
                            ),
                          ),
                        ),
                      ),
                      Page.setup => LayoutBuilder(
                        builder: (context, bounds) => bounds.maxWidth >= 1200
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(48),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1100,
                                      maxHeight: 640,
                                    ),
                                    child: _setupContent(context),
                                  ),
                                ),
                              )
                            : _setupContent(context),
                      ),
                      Page.board => switch (true) {
                        _ when current == null => Center(
                          child: FilledButton(
                            onPressed: () => setState(() => page = Page.setup),
                            child: const Text('Create a match'),
                          ),
                        ),
                        _ => switch (true) {
                          _ when handoff && !_boardPrebuilt =>
                            const SizedBox.expand(),
                          _ => _handoffBoard(
                            hidden: handoff,
                            child: MatchView(
                              // The key holds while the board is revealed; a
                              // move during a handoff rebuilds it hidden.
                              key: ValueKey((
                                current.seed,
                                _handoffGeneration,
                                handoff
                                    ? current.events.length
                                    : _revealedEvents,
                              )),
                              suspended: handoff,
                              state: current,
                              onEvent: dispatch,
                              onUndo: _turnUndo.canUndo(current)
                                  ? _undoMove
                                  : null,
                              onPlayAgain: _playAgain,
                              onHome: () {
                                _pauseAi();
                                setState(() => page = Page.home);
                              },
                              onRules: () {
                                _pauseAi();
                                setState(() => page = Page.rules);
                              },
                              onSettings: () => _showSettings(context),
                              pauseInBackground: pauseInBackground,
                              computerSeats: aiSeats,
                              visibleSeat: oneHumanMatch
                                  ? 0
                                  : current.actingSeat,
                              observing: aiActing,
                              fastForwardingBots:
                                  _skippingBots && !_destructionPause.active,
                              cardDestruction: _cardDestruction,
                              autoSkipBots: autoSkipBots,
                              onAutoSkipBotsChanged: _setAutoSkipBots,
                              onFastForward: aiActing && !autoSkipBots
                                  ? _fastForwardBots
                                  : null,
                              tradeReplyAllowed:
                                  oneHumanMatch &&
                                  (!autoSkipBots || !_skippingBots) &&
                                  current.offers.any(
                                    (offer) =>
                                        offer.proposer == current.active &&
                                        offer.canRespond(0),
                                  ),
                            ),
                          ),
                        },
                      },
                      Page.rules => RulesPage(
                        key: const ValueKey('stone-rules-page'),
                        onBack: () => setState(() => page = Page.home),
                      ),
                    },
                    if (page == Page.board && handoff && current != null)
                      Positioned.fill(
                        child: Material(
                          color: gameColor(context, const Color(0xff101e25)),
                          child: Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(20),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 560,
                                ),
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.lock_outline,
                                              size: 44,
                                              color: gameColor(
                                                context,
                                                const Color(0xffe5c183),
                                              ),
                                            ),
                                            const SizedBox(width: 20),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Pass the device',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .headlineSmall,
                                                  ),
                                                  Text(
                                                    current
                                                        .players[current
                                                                .tactical
                                                                ?.responder ??
                                                            current.active]
                                                        .id,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleLarge,
                                                  ),
                                                  Text(
                                                    current.tactical == null
                                                        ? 'Your turn'
                                                        : 'Private tactical response',
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 20),
                                        Semantics(
                                          identifier: 'match-ready',
                                          child: FilledButton.icon(
                                            key: ValueKey('match-ready'),
                                            onPressed: () {
                                              setState(() => handoff = false);
                                              _syncAi();
                                            },
                                            icon: const Icon(
                                              Icons.visibility_outlined,
                                            ),
                                            label: const Text("I'm ready"),
                                          ),
                                        ),
                                        Builder(
                                          builder: (context) => TextButton.icon(
                                            key: const ValueKey(
                                              'handoff-actions',
                                            ),
                                            onPressed: () =>
                                                _showMatchActions(context),
                                            icon: const Icon(
                                              Icons.layers_outlined,
                                            ),
                                            label: const Text('Actions'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      },
    );
  }
}
