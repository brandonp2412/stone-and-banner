// ignore_for_file: prefer_interpolation_to_compose_strings
import 'dart:math' as math;
import 'dart:async';
import 'dart:ui' as ui;

import 'compact_layout.dart';
import 'cost_chips.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show listEquals, mapEquals, visibleForTesting;
import 'package:flutter/semantics.dart' show SemanticsProperties;

import 'game_colors.dart';

import 'package:flutter/services.dart';

import 'dock_label_layout.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/advanced.dart';
import '../engine/emotes.dart';
import '../engine/cards.dart';
import '../engine/card_destruction.dart';
import '../engine/board.dart';
import '../engine/game.dart';
import '../engine/match.dart';
import '../network/room_protocol.dart';
import '../network/p2p_transport.dart';
import 'strategy_hand.dart';
import 'card_effect.dart';
import 'strategy_card_art.dart';
import 'labels.dart';
import 'resource_harvest.dart';
import 'resource_icon.dart';
import 'resource_label.dart';
import 'trade_market.dart';
import 'focus_hint.dart';
import 'gameplay_hint.dart';
import 'match_activity.dart';
import 'emote_icon.dart';
import 'match_end_modal.dart';
import 'board_event_effects.dart';
import 'dice_roll.dart';
import 'display_rate.dart';
import 'bot_turn_transition.dart';
import 'invasion_meter.dart';

import 'match_tactical_panel.dart';
import 'text_cache.dart';

part 'match_board_painter.dart';
part 'match_board_interaction.dart';
part 'match_board_view.dart';
part 'match_board_effects.dart';
part 'match_destruction_effect.dart';
part 'match_trade.dart';
part 'match_card_composer.dart';
part 'match_player_controls.dart';
part 'match_mobile_controls.dart';
part 'match_action_panel.dart';
part 'match_resource_tray.dart';

enum _Move {
  inspect,
  village,
  road,
  upgrade,
  bandit,
  fortify,
  recruit,
  activate,
  promote,
  guardMove,
}

class MatchView extends StatefulWidget {
  const MatchView({
    super.key,
    required this.state,
    required this.onEvent,
    this.onUndo,
    this.observing = false,
    this.archivedReplay = false,
    this.tradeReplyAllowed = false,
    this.online = false,
    this.onlineView,
    this.onlineTurnSeconds,
    this.readOnlineTurnSeconds,
    this.multiplayerPaused = false,
    this.viewingSeat,
    this.computerSeats = const <int>{},
    this.visibleSeat,
    this.waitingMessage,
    this.onFastForward,
    this.fastForwardingBots = false,
    this.cardDestruction,
    this.autoSkipBots = false,
    this.onAutoSkipBotsChanged,
    this.onHome,
    this.onPlayAgain,
    this.onLeaveRoom,
    this.onRules,
    this.onSettings,
    this.pauseInBackground = true,
    this.onEmote,
    this.networkEmote,
    this.networkEmoteSeat,
    this.networkEmoteSerial = 0,
    this.networkEmoteLog = const [],
    this.suspended = false,
  });
  final MatchState state;
  final ValueChanged<MatchEvent> onEvent;
  final VoidCallback? onUndo;
  final bool observing;
  final bool archivedReplay;

  /// Off-turn trade recipients can answer offers without acquiring turn control.
  final bool tradeReplyAllowed;
  final bool online;
  final int? onlineTurnSeconds;
  final int? Function()? readOnlineTurnSeconds;
  final bool multiplayerPaused;
  final Map<String, dynamic>? onlineView;
  final int? viewingSeat;
  final Set<int> computerSeats;
  final int? visibleSeat;
  final String? waitingMessage;
  final VoidCallback? onFastForward;
  final bool fastForwardingBots;
  final CardDestruction? cardDestruction;
  final bool autoSkipBots;
  final ValueChanged<bool>? onAutoSkipBotsChanged;
  final VoidCallback? onHome, onLeaveRoom, onRules, onPlayAgain;
  final Future<void> Function()? onSettings;
  final bool pauseInBackground;
  final ValueChanged<String>? onEmote;
  final String? networkEmote;
  final int? networkEmoteSeat;
  final int networkEmoteSerial;

  /// Recent room reactions; several can arrive before the next frame.
  final List<EmoteEvent> networkEmoteLog;

  /// Built ahead of a hot-seat handoff while the handoff screen covers it.
  /// The turn clock, incoming-trade dialog and keyboard shortcuts wait until
  /// the player reveals the board. The caller hides and mutes the view.
  final bool suspended;
  @override
  State<MatchView> createState() => _MatchViewState();
}

class _MatchViewState extends State<MatchView> with TickerProviderStateMixin {
  void _updateView(VoidCallback update) => setState(update);

  final _emoteAnchor = LayerLink();
  final _playerTileLinks = <int, LayerLink>{};
  LayerLink _playerTileLink(int seat) =>
      _playerTileLinks.putIfAbsent(seat, LayerLink.new);
  List<int> _playerBarSeats = const [];
  int? _playerBarColumns;

  /// Toasts in one column of player cards replace each other.
  int _toastColumn(int seat) {
    final index = _playerBarSeats.indexOf(seat);
    final columns = _playerBarColumns;
    if (index < 0) return seat;
    return columns == null ? index : index % columns;
  }

  /// A toast hangs below the lowest card in its column.
  LayerLink _toastAnchor(int seat) {
    final index = _playerBarSeats.indexOf(seat);
    final columns = _playerBarColumns;
    if (columns != null &&
        index >= 0 &&
        index < columns &&
        index + columns < _playerBarSeats.length) {
      return _playerTileLink(_playerBarSeats[index + columns]);
    }
    return _playerTileLink(seat);
  }

  final _resourceAnchors = {for (final r in Resource.values) r: LayerLink()};
  _Move choice = _Move.inspect;
  final _realmPreviewTiers = <(int, StrategyDeck), int>{};
  StrategyCard? _mapCard;
  List<PlayStrategyCard> _mapCardOptions = const [];
  bool get _choosingCardTarget =>
      _mapCard != null && _mapCardOptions.isNotEmpty;
  bool get _mapCardUsesRoads =>
      {CardPower.freeRoad, CardPower.sabotageRoad}.contains(_mapCard?.power);
  bool get _mapCardUsesTiles => {
    CardPower.moveBandit,
    CardPower.massExhaust,
    CardPower.swapNumbers,
  }.contains(_mapCard?.power);

  /// The first hex picked for a number swap; the second tap completes it.
  int? _swapFirstTile;
  Set<int> get _mapCardEdges => _mapCardUsesRoads
      ? {
          for (final option in _mapCardOptions)
            if (option.vertex != null) option.vertex!,
        }
      : {};
  Set<int> get _mapCardTiles {
    if (!_mapCardUsesTiles) return {};
    final first = _swapFirstTile;
    if (_mapCard?.power == CardPower.swapNumbers && first != null) {
      return {
        first,
        for (final option in _mapCardOptions)
          if (option.tile == first) option.otherTile!,
      };
    }
    return {
      for (final option in _mapCardOptions)
        if (option.tile != null) option.tile!,
    };
  }

  Set<int> get _mapCardVertices {
    if (!_choosingCardTarget || _mapCardUsesRoads || _mapCardUsesTiles) {
      return {};
    }
    if (_mapCard?.power == CardPower.seizeGood) {
      final rivals = {
        for (final option in _mapCardOptions)
          if (option.target != null) option.target!,
      };
      return {
        for (final entry in s.sites.entries)
          if (rivals.contains(entry.value.owner)) entry.key,
      };
    }
    return {
      for (final option in _mapCardOptions)
        if (option.vertex != null) option.vertex!,
    };
  }

  /// Junctions where the viewer's pushed-off Guard can retreat.
  Set<int> get _retreatVertices {
    final w = s.tactical;
    if (widget.observing ||
        w == null ||
        w.kind != TacticalKind.retreat ||
        w.responder != viewerSeat ||
        w.guardMove == null) {
      return const {};
    }
    final move = w.guardMove!;
    return MatchEngine.retreatChoices(s, move.from, move.to).toSet();
  }

  int? selectedGuard;

  bool get _hasActionSelection =>
      choice != _Move.inspect || _choosingCardTarget;

  void _clearActionSelection() {
    choice = _Move.inspect;
    selectedGuard = null;
    _mapCard = null;
    _mapCardOptions = const [];
    _swapFirstTile = null;
  }

  void _cancelActionSelection() => setState(_clearActionSelection);

  void _toggleAction(_Move action) => setState(() {
    final wasSelected = choice == action;
    _clearActionSelection();
    if (!wasSelected) choice = action;
    _mobilePage = null;
  });
  final _boardHoverPosition = ValueNotifier<Offset?>(null);
  // An idle display would show the start of the throw at a crawl.
  late final _diceRoll = ValueNotifier<RollDice?>(null)
    ..addListener(
      () => DisplayRate.setHeld(
        this,
        _rollingDice != null && !MediaQuery.disableAnimationsOf(context),
      ),
    );
  RollDice? get _rollingDice => _diceRoll.value;
  set _rollingDice(RollDice? value) => _diceRoll.value = value;
  bool _skipBotDice = false;
  int _diceAnimationSerial = 0;
  late final AnimationController _roadController;
  late final AnimationController _boardEntrance;
  late final Animation<double> _boardEntranceScale;
  late final Animation<double> _roadReveal;
  late final AnimationController _destructionMotion =
      AnimationController(
        vsync: this,
        duration: CardDestruction.duration,
        // Reduced motion still shows the loss banner for its full time.
        animationBehavior: AnimationBehavior.preserve,
        value: 1,
      )..addStatusListener((status) {
        DisplayRate.setHeld(_destructionMotion, status.isAnimating);
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _destruction = null);
        }
      });
  CardDestruction? _destruction;

  /// Losses each player has not yet had a whole turn to notice.
  final _lossMarks = <CardDestruction>[];
  int? _animatedRoad;
  int? _animatedRoadStart;
  Timer? _turnClock;
  final _turnSeconds = ValueNotifier(90);
  int get _secondsLeft => _turnSeconds.value;
  set _secondsLeft(int value) => _turnSeconds.value = value;

  // The timer must not rebuild the board, action rail and resource tray.
  Widget _clockLabel(
    String Function(String) label, {
    Key? key,
    TextStyle? style,
    int? maxLines,
    TextOverflow? overflow,
  }) => ValueListenableBuilder<int>(
    valueListenable: _turnSeconds,
    builder: (context, seconds, _) => Text(
      label('${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'),
      key: key,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    ),
  );
  int? _expiredEventCount;
  bool _endModalDismissed = false;
  bool _hintsEnabled = true;
  bool _hintsLoaded = false;
  final Set<String> _seenHints = {};
  String? _dismissedHintContext;
  bool _incomingTradeOpen = false;
  _TradeDraft? _tradeDraft;
  bool get _tradeComposerOpen => _tradeDraft != null;
  _CardDraft? _cardDraft;
  bool get _cardComposerOpen =>
      _cardDraft != null && !_tradeComposerOpen && !_discardComposerOpen;
  int? _incomingDialogOfferId;
  BuildContext? _incomingDialogContext;
  final Set<int> _notifiedTradeOfferIds = {};
  int? _waitingBotOfferId;
  int _botOfferSeconds = 30;
  int? _expiredBotOfferId;
  bool _discardMinimized = false;
  final _discardClock = ValueNotifier(45);
  bool _discardTimeoutSent = false;
  final Map<Resource, int> _discardSelection = {};

  Future<void> _loadHints() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _hintsEnabled = prefs.getBool('gameplay_hints_enabled') ?? true;
      _seenHints
        ..clear()
        ..addAll(prefs.getStringList('gameplay_hints_seen_v1') ?? []);
      _dismissedHintContext = null;
      _hintsLoaded = true;
    });
  }

  final _realmHintTarget = GlobalKey();
  final _actionsHintTarget = GlobalKey();
  final _boardHintTarget = GlobalKey();
  final _turnHintTarget = GlobalKey();
  final _panelHintTarget = GlobalKey();
  final _tabHintTargets = List.generate(3, (_) => GlobalKey());

  String get _hintContext =>
      '${s.seed}:${s.phase}:${s.tactical?.id}:$_tab:$move:$_mobilePage';

  GameplayHint? get _activeGameplayHint {
    if (!_hintsLoaded ||
        !_hintsEnabled ||
        // Never interrupt board placement, tactical responses or other actions
        // with explanatory overlays. General tab guidance remains optional.
        s.tactical != null ||
        s.phase != MatchPhase.actions ||
        move != _Move.inspect ||
        // Multiplayer instruction overlays can consume a timed turn. Players
        // can still consult the rulebook without blocking each other's game.
        widget.online ||
        widget.observing ||
        _dismissedHintContext == _hintContext) {
      return null;
    }
    if (s.active != viewerSeat) return null;
    final id = switch (_tab) {
      1 => 'trade',
      2 => 'cards',
      3 => 'realm',
      _ =>
        !_seenHints.contains('town') &&
                s.players[viewerSeat].developments.values.every(
                  (level) => level == 0,
                ) &&
                s.sites.values.any(
                  (site) =>
                      site.owner == viewerSeat &&
                      site.structure != Structure.village,
                )
            ? 'town'
            : 'actions',
    };
    return _seenHints.contains(id) ? null : gameplayHints[id];
  }

  Future<void> _dismissGameplayHint(GameplayHint hint) async {
    setState(() {
      _seenHints.add(hint.id);
      _dismissedHintContext = _hintContext;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'gameplay_hints_seen_v1',
      _seenHints.toList()..sort(),
    );
  }

  Widget _gameplayHint(bool mobile, GameplayHint hint) {
    final onMap = !mobile || _mobilePage == null;
    final target = switch (true) {
      _ when hint.id == 'town' =>
        (mobile && onMap ? _actionsHintTarget : _realmHintTarget),
      _ => switch (true) {
        _ when hint.id == 'roll' || hint.id == 'invasion' =>
          (onMap ? _turnHintTarget : _panelHintTarget),
        _ => switch (true) {
          _ when s.tactical != null => _panelHintTarget,
          _ => switch (true) {
            _ when ['trade', 'cards', 'realm', 'actions'].contains(hint.id) =>
              (switch (true) {
                _ when mobile && onMap => _actionsHintTarget,
                _ =>
                  hint.id == 'realm' ? _realmHintTarget : _tabHintTargets[_tab],
              }),
            _ => onMap ? _boardHintTarget : _panelHintTarget,
          },
        },
      },
    };
    return FocusHint(
      key: ValueKey(
        hint.id == 'town' ? 'town-production-hint' : 'gameplay-hint-${hint.id}',
      ),
      target: target,
      title: hint.title,
      explanation: hint.explanation,
      actionLabel: hint.id == 'town' ? 'Realm' : 'Got it',
      onOpen: () {
        unawaited(_dismissGameplayHint(hint));
        if (hint.id == 'town') {
          if (mobile) {
            _openMobileCategory(3);
          } else {
            _actionTabController.animateTo(_actionTabs.indexOf(3));
          }
          setState(() => _dismissedHintContext = _hintContext);
        }
      },
      onDismiss: () => unawaited(_dismissGameplayHint(hint)),
    );
  }

  late final AnimationController _numberPulseController;
  late final AnimationController _banditBlockController;
  int? _humiliatedBanditTile;
  late final AnimationController _cardsTabController;
  late final AnimationController _cityFallController;
  late final AnimationController _crownRoadController;
  late final AnimationController _roadBreakController;
  int? _brokenRoadOwner, _roadBreakVertex;
  List<int> _brokenRoadRoute = const [];
  int _roadBeforeBreak = 0, _roadAfterBreak = 0;
  bool _roadAwardLost = false;
  int? _crownRoadWinner;
  List<int> _crownRoadRoute = const [];
  String? _emote;
  int _emoteSerial = 0;
  String? _fallenCityOwner;
  int _fallenCityVp = 0;

  @override
  void initState() {
    super.initState();
    _updateActionTabs();
    if (s.phase != MatchPhase.finished) P2pTransport.trackActiveMatch(true);
    FocusManager.instance.addEarlyKeyEventHandler(_handleMainActionKey);
    _secondsLeft = widget.onlineTurnSeconds ?? (widget.online ? 150 : 90);
    unawaited(loadResourceIconPack(resourceIconStyle.value));
    unawaited(loadTabletopArt());
    unawaited(_loadHints());
    _scheduleIncomingTrade();
    _turnClock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || widget.suspended) return;
      if (widget.online && widget.readOnlineTurnSeconds != null) {
        final remaining = widget.readOnlineTurnSeconds!();
        if (remaining != null) _secondsLeft = remaining;
      }
      if (widget.multiplayerPaused ||
          s.phase == MatchPhase.finished ||
          (!widget.online &&
              _activeGameplayHint != null &&
              s.pendingDiscards.isEmpty &&
              s.offers.isEmpty &&
              (ModalRoute.of(context)?.isCurrent ?? true)) ||
          (!widget.online &&
              widget.pauseInBackground &&
              WidgetsBinding.instance.lifecycleState != null &&
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed)) {
        return;
      }
      final incomingBotOffer = s.offers
          .where(
            (o) =>
                o.canRespond(viewerSeat) &&
                widget.computerSeats.contains(o.proposer) &&
                o.proposer == s.active,
          )
          .firstOrNull;
      if (_waitingBotOfferId != incomingBotOffer?.id) {
        _waitingBotOfferId = incomingBotOffer?.id;
        _botOfferSeconds = 30;
      }
      if (incomingBotOffer != null && !widget.observing) {
        if (_botOfferSeconds > 0) _botOfferSeconds--;
        if (_botOfferSeconds == 0 &&
            _expiredBotOfferId != incomingBotOffer.id) {
          _expiredBotOfferId = incomingBotOffer.id;
          if (_incomingTradeOpen &&
              !(ModalRoute.of(context)?.isCurrent ?? true)) {
            Navigator.of(context)
                .popUntil((route) => route == ModalRoute.of(context));
          }
          send(RespondTrade(viewerSeat, false, offerId: incomingBotOffer.id));
          return;
        }
      }
      if (s.pendingDiscards.containsKey(viewerSeat) &&
          s.canDiscard(viewerSeat) &&
          !widget.observing) {
        if (_discardClock.value > 0) _discardClock.value--;
        if (_discardClock.value == 0 && !_discardTimeoutSent) {
          _discardTimeoutSent = true;
          send(
            DiscardResources(
              viewerSeat,
              MatchEngine.suggestedDiscard(s, viewerSeat),
            ),
          );
          return;
        }
      }
      if (widget.readOnlineTurnSeconds == null && _secondsLeft > 0) {
        _secondsLeft--;
      }
      if (_secondsLeft == 0 &&
          !widget.online &&
          (!widget.observing ||
              s.offers.any(
                (o) => o.canRespond(viewerSeat) && o.proposer == s.active,
              )) &&
          _expiredEventCount != s.events.length) {
        final unanswered = s.offers
            .where((o) => o.canRespond(viewerSeat) && o.proposer == s.active)
            .firstOrNull;
        final event = unanswered != null
            ? RespondTrade(viewerSeat, false, offerId: unanswered.id)
            : MatchEngine.idleEvent(s);
        if (event != null) {
          _expiredEventCount = s.events.length;
          if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
            Navigator.of(context)
                .popUntil((route) => route == ModalRoute.of(context));
          }
          send(event);
        }
      }
    });
    _boardEntrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
      value: 1,
    );
    _boardEntranceScale = Tween<double>(begin: .12, end: 1).animate(
      CurvedAnimation(parent: _boardEntrance, curve: Curves.easeOutCubic),
    );
    if (!widget.archivedReplay &&
        s.events.isEmpty &&
        s.phase == MatchPhase.setupVillage) {
      _boardEntrance.forward(from: 0);
    }
    _roadController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
      value: 1,
    );
    _roadReveal = CurvedAnimation(
      parent: _roadController,
      curve: Curves.easeOutCubic,
    );
    _cardsTabController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2900),
      value: 1,
    );
    _cityFallController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3400),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _fallenCityOwner = null);
          }
        });
    _roadBreakController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3400),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _brokenRoadOwner = null);
          }
        });
    _crownRoadController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3200),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _crownRoadWinner = null);
          }
        });
    _numberPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1550),
      value: 1,
    );
    _banditBlockController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1850),
      value: 1,
    );
  }

  MatchState get s => widget.state;

  _BoardLegalTargets? _lastBoardTargets;
  _BoardLegalTargets get _boardTargets {
    final current = s;
    final cached = _lastBoardTargets;
    if (cached != null && identical(cached.state, current)) return cached;
    return _lastBoardTargets = _BoardLegalTargets(current);
  }

  PlayerState get inventoryOwner =>
      s.players[_discardComposerOpen
          ? viewerSeat
          : (widget.viewingSeat ?? viewerSeat)];
  int get viewerSeat =>
      widget.visibleSeat ?? widget.viewingSeat ?? s.actingSeat;
  _Move get move =>
      (s.blocksTurnForDiscard || s.pendingDiscards.containsKey(viewerSeat))
      ? _Move.inspect
      : switch (s.phase) {
          MatchPhase.setupVillage => _Move.village,
          MatchPhase.setupRoad => _Move.road,
          MatchPhase.bandit => _Move.bandit,
          _ => choice,
        };
  bool get _discardComposerOpen =>
      !widget.archivedReplay &&
      !widget.observing &&
      !_discardMinimized &&
      s.canDiscard(viewerSeat);

  bool get _resourceComposerOpen =>
      _tradeComposerOpen || _discardComposerOpen || _cardDraft != null;

  int get _discardTotal => _discardSelection.values.fold(0, (a, b) => a + b);

  bool _canSelectDiscard(Resource good) =>
      _discardComposerOpen &&
      _discardTotal < (s.pendingDiscards[viewerSeat] ?? 0) &&
      (_discardSelection[good] ?? 0) <
          (s.players[viewerSeat].stores[good] ?? 0);

  void _selectDiscard(Resource good) {
    if (!_canSelectDiscard(good)) return;
    setState(
      () => _discardSelection.update(
        good,
        (count) => count + 1,
        ifAbsent: () => 1,
      ),
    );
  }

  void _removeDiscard(Resource good) {
    if (!_discardComposerOpen) return;
    setState(() {
      final count = _discardSelection[good] ?? 0;
      if (count <= 1) {
        _discardSelection.remove(good);
      } else {
        _discardSelection[good] = count - 1;
      }
    });
  }

  void _minimizeDiscard() => setState(() => _discardMinimized = true);

  void _submitDiscard({bool automatic = false}) {
    if (!_discardComposerOpen) return;
    final seat = viewerSeat;
    final goods = automatic
        ? MatchEngine.suggestedDiscard(s, seat)
        : Map<Resource, int>.of(_discardSelection);
    if (goods.values.fold<int>(0, (a, b) => a + b) != s.pendingDiscards[seat] ||
        goods.entries.any(
          (entry) => entry.value > (s.players[seat].stores[entry.key] ?? 0),
        )) {
      return;
    }
    _minimizeDiscard();
    send(DiscardResources(seat, goods));
  }

  Widget _discardTopPanel() {
    final required = s.pendingDiscards[viewerSeat]!;
    final total = _discardTotal;
    final gold = gameColor(context, const Color(0xffe5c183));
    final muted = gameColor(context, const Color(0xffabbfc2));
    return Material(
      key: const ValueKey('inline-discard-panel'),
      color: gameColor(context, const Color(0xff182a31)),
      elevation: 5,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Semantics(
                  identifier: 'minimize-discard',
                  child: IconButton(
                    key: const ValueKey('minimize-discard'),
                    tooltip: 'Later · inspect the board',
                    onPressed: _minimizeDiscard,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Discard $required resources',
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: _discardClock,
                  builder: (context, seconds, _) =>
                      Text('${seconds}s', style: TextStyle(color: muted)),
                ),
                const SizedBox(width: 8),
                Text(
                  '$total / $required selected',
                  style: TextStyle(color: gold, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            LinearProgressIndicator(value: total / required, color: gold),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'A 7 was rolled. Tap your resources below to discard half your hand.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                    if (total > 0)
                      Wrap(
                        spacing: 4,
                        children: [
                          for (final good in Resource.values)
                            if ((_discardSelection[good] ?? 0) > 0)
                              Semantics(
                                identifier: 'discard-return-${good.name}',
                                child: ActionChip(
                                  key: ValueKey('discard-return-${good.name}'),
                                  avatar: ResourceIcon(good, size: 20),
                                  label: Text('−${_discardSelection[good]}'),
                                  tooltip: 'Return one ${good.displayName}',
                                  onPressed: () => _removeDiscard(good),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Semantics(
                  identifier: 'auto-discard',
                  child: OutlinedButton(
                    key: const ValueKey('auto-discard'),
                    onPressed: () => _submitDiscard(automatic: true),
                    child: const Text('Auto-discard'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    identifier: 'discard-confirm',
                    child: FilledButton(
                      key: const ValueKey('discard-confirm'),
                      onPressed: total == required
                          ? () => _submitDiscard()
                          : null,
                      child: Text('Discard $required'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String? get _turnBlockReason => switch (true) {
    _ when s.phase == MatchPhase.finished => 'This match has ended.',
    _ when widget.multiplayerPaused => 'The match is paused.',
    _ when widget.online && widget.observing && s.actingSeat == viewerSeat =>
      'Wait for the room to sync before acting.',
    _ when s.pendingDiscards.containsKey(viewerSeat) =>
      'Choose resources to discard first.',
    _ when s.blocksTurnForDiscard => 'Wait for everyone to discard.',
    _ when widget.observing || s.actingSeat != viewerSeat =>
      "It's not your turn.",
    _ when s.tactical != null => 'Resolve or pass the response first.',
    _ => null,
  };

  void send(MatchEvent event) {
    final isTradeResponse =
        event is RespondTrade ||
        (event is ProposeTrade && event.counterOf != null);
    final ownDiscard =
        event is DiscardResources &&
        event.player == viewerSeat &&
        s.canDiscard(viewerSeat);
    if ((!ownDiscard &&
            (s.blocksTurnForDiscard ||
                s.pendingDiscards.containsKey(viewerSeat))) ||
        (widget.observing && !(widget.tradeReplyAllowed && isTradeResponse)) ||
        (widget.online &&
            s.actingSeat != viewerSeat &&
            !isTradeResponse &&
            !ownDiscard)) {
      return;
    }
    widget.onEvent(event);
    _cancelActionSelection();
  }

  final _panelScroll = List.generate(4, (_) => ScrollController());
  // Build controls keyed by what they display, so a state change that leaves
  // a button unchanged neither rebuilds nor re-lays it out.
  final _actionButtons = <_Move, (Object, Widget)>{};
  (List<Widget>, Widget)? _lastBuildGrid;

  bool get _compact => MediaQuery.sizeOf(context).height < 350;

  int get _cardCount => s.players[viewerSeat].cards.length;

  int _tab = 0;
  // null: map; -1: full-screen actions.
  int? _mobilePage;

  late TabController _actionTabController;
  List<int> _actionTabs = const [];

  void _updateActionTabs() {
    final showCards = _cardCount > 0;
    if (_actionTabs.isNotEmpty && _actionTabs.contains(2) == showCards) {
      return;
    }
    if (_actionTabs.isNotEmpty) _actionTabController.dispose();
    _actionTabs = [0, 1, if (showCards) 2, 3];
    if (!_actionTabs.contains(_tab)) _tab = 0;
    _actionTabController = TabController(
      length: _actionTabs.length,
      initialIndex: _actionTabs.indexOf(_tab),
      vsync: this,
    )..addListener(_onActionTabChanged);
  }

  void _onActionTabChanged() {
    final tab = _actionTabs[_actionTabController.index];
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      if (tab != 0) {
        choice = _Move.inspect;
        selectedGuard = null;
      }
    });
  }

  void _openMobileCategory(int tab) {
    final index = _actionTabs.indexOf(tab);
    if (index < 0) return;
    if (_mobilePage == null) {
      _actionTabController.index = index;
    } else {
      _actionTabController.animateTo(index);
    }
    setState(() {
      _mobilePage = -1;
    });
  }

  void _openMobileActions() {
    if (_cardCount > 0 && _actionTabs.contains(2)) {
      _openMobileCategory(2);
    } else {
      _openMobileCategory(0);
    }
  }

  void _backMobile() => setState(() => _mobilePage = null);

  // Pages are keyed by tab, so gaining or spending the last card moves the
  // other pages instead of rebuilding the whole panel. TabBarView follows the
  // replacement controller itself.
  Widget _actionTabView(Widget Function(int) buildPage) => TabBarView(
    controller: _actionTabController,
    physics: s.tactical != null || _resourceComposerOpen
        ? const NeverScrollableScrollPhysics()
        : null,
    children: [
      for (final tab in _actionTabs)
        Builder(
          key: ValueKey('action-page-$tab'),
          builder: (_) => buildPage(tab),
        ),
    ],
  );

  @override
  void dispose() {
    DisplayRate.setHeld(_destructionMotion, false);
    _destructionMotion.dispose();
    if (s.phase != MatchPhase.finished) P2pTransport.trackActiveMatch(false);
    FocusManager.instance.removeEarlyKeyEventHandler(_handleMainActionKey);
    _boardHoverPosition.dispose();
    DisplayRate.setHeld(this, false);
    _diceRoll.dispose();
    _turnSeconds.dispose();
    _discardClock.dispose();
    _turnClock?.cancel();
    _boardEntrance.dispose();
    _roadController.dispose();
    _numberPulseController.dispose();
    _banditBlockController.dispose();
    _cardsTabController.dispose();
    _actionTabController.dispose();
    _cityFallController.dispose();
    _crownRoadController.dispose();
    _roadBreakController.dispose();
    for (final controller in _panelScroll) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Runs [action] once the current frame has fully finished. Navigator only
  /// absorbs taps after closing a route between frames. Closing one inside a
  /// post-frame callback leaves its barrier live for another frame, and a tap
  /// on it then asks to leave the match.
  void _afterFrame(VoidCallback action) => WidgetsBinding.instance
      .addPostFrameCallback((_) => scheduleMicrotask(action));

  @override
  void didUpdateWidget(covariant MatchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = s.phase != MatchPhase.finished;
    if (active != (oldWidget.state.phase != MatchPhase.finished)) {
      P2pTransport.trackActiveMatch(active);
    }
    final oldSeat =
        oldWidget.visibleSeat ??
        oldWidget.viewingSeat ??
        oldWidget.state.actingSeat;
    final draft = _tradeDraft;
    if (draft != null &&
        (oldWidget.state.seed != s.seed ||
            oldSeat != viewerSeat ||
            !_tradeStillAllowed(draft))) {
      _tradeDraft = null;
    }
    if (oldWidget.state.seed != s.seed ||
        oldWidget.state.events.length > s.events.length ||
        oldSeat != viewerSeat) {
      _notifiedTradeOfferIds.clear();
    }
    if (_incomingDialogOfferId != null &&
        !s.offers.any(
          (offer) =>
              offer.id == _incomingDialogOfferId && _canReplyToIncoming(offer),
        )) {
      final offerId = _incomingDialogOfferId;
      _afterFrame(() {
        if (!mounted || _incomingDialogOfferId != offerId) return;
        final dialogContext = _incomingDialogContext;
        if (dialogContext == null || !dialogContext.mounted) return;
        final route = ModalRoute.of(dialogContext);
        // Remove this exact stale dialog, even if a mandatory discard or
        // tactical response opened over it. Do not pop unrelated routes.
        if (route != null && route.isActive) {
          Navigator.of(dialogContext).removeRoute(route);
        }
      });
    }
    if (s.pendingDiscards.containsKey(viewerSeat) &&
        (oldSeat != viewerSeat ||
            oldWidget.state.seed != s.seed ||
            !oldWidget.state.pendingDiscards.containsKey(viewerSeat))) {
      _discardClock.value = 45;
      _discardSelection.clear();
      _discardMinimized = false;
      _discardTimeoutSent = false;
    }
    if (s.pendingDiscards.containsKey(viewerSeat)) {
      var remaining = s.pendingDiscards[viewerSeat]!;
      for (final good in Resource.values) {
        final count = math.min(
          remaining,
          math.min(
            _discardSelection[good] ?? 0,
            s.players[viewerSeat].stores[good] ?? 0,
          ),
        );
        if (count <= 0) {
          _discardSelection.remove(good);
        } else {
          _discardSelection[good] = count;
          remaining -= count;
        }
      }
    }
    if (!s.pendingDiscards.containsKey(viewerSeat)) {
      _discardSelection.clear();
      _discardMinimized = false;
      _discardTimeoutSent = false;
    }
    if (oldWidget.state.active != s.active ||
        (oldWidget.state.pendingDiscards.containsKey(viewerSeat) &&
            !s.pendingDiscards.containsKey(viewerSeat))) {
      _afterFrame(() {
        if (mounted && !(ModalRoute.of(context)?.isCurrent ?? true)) {
          Navigator.of(context)
              .popUntil((route) => route == ModalRoute.of(context));
        }
        if (mounted) _scheduleIncomingTrade();
      });
    } else {
      _scheduleIncomingTrade();
    }
    final previousSeat =
        oldWidget.visibleSeat ??
        oldWidget.viewingSeat ??
        oldWidget.state.active;
    if (s.seed == oldWidget.state.seed && previousSeat == viewerSeat) {
      // Compare copies, so receiving a card also registers when another card
      // was played or discarded in the same update.
      final previousCards = oldWidget.state.players[previousSeat].cards
          .toList();
      final gainedCards = s.players[viewerSeat].cards.where((card) {
        final index = previousCards.indexWhere(
          (previous) =>
              previous.track == card.track && previous.index == card.index,
        );
        if (index < 0) return true;
        previousCards.removeAt(index);
        return false;
      }).toList();
      if (gainedCards.isNotEmpty) {
        if (!widget.fastForwardingBots &&
            !oldWidget.fastForwardingBots &&
            !MediaQuery.disableAnimationsOf(context)) {
          _cardsTabController.forward(from: 0);
        }
      }
    } else {
      _cardsTabController.value = 1;
    }
    if (s.seed != oldWidget.state.seed ||
        s.events.length < oldWidget.state.events.length) {
      _destruction = null;
      _destructionMotion.value = 1;
      _animatedRoad = null;
      _animatedRoadStart = null;
      _roadController.value = 1;
      _crownRoadWinner = null;
      _crownRoadRoute = const [];
      _crownRoadController.reset();
      _roadBreakController.reset();
      _brokenRoadOwner = null;
      _brokenRoadRoute = const [];
      _roadBreakVertex = null;
      _dismissedHintContext = null;
      _mapCard = null;
      _mapCardOptions = const [];
    }
    if (s.phase != oldWidget.state.phase ||
        (s.phase == MatchPhase.finished && s.seed != oldWidget.state.seed)) {
      _endModalDismissed = false;
    }
    if (_cardCount == 0) {}
    _updateActionTabs();
    final skipping =
        _skipBotDice ||
        widget.fastForwardingBots ||
        oldWidget.fastForwardingBots;
    final explicitDestruction = widget.cardDestruction;
    final destruction =
        explicitDestruction != null &&
            explicitDestruction != oldWidget.cardDestruction
        ? explicitDestruction
        : CardDestruction.between(oldWidget.state, s);
    if (s.seed != oldWidget.state.seed) {
      _lossMarks.clear();
    } else {
      final endedTurn = s.turnSerial != oldWidget.state.turnSerial
          ? oldWidget.state.active
          : null;
      _lossMarks.removeWhere(
        (loss) =>
            loss.owner == endedTurn ||
            loss.eventCount > s.events.length ||
            !loss.standsIn(s),
      );
    }
    if (destruction != null) _lossMarks.add(destruction);
    final personalLoss = destruction?.owner == viewerSeat;
    if (destruction != null &&
        (personalLoss || !MediaQuery.disableAnimationsOf(context))) {
      _destruction = destruction;
      _mobilePage = null;
      _destructionMotion.duration = CardDestruction.durationFor(
        personal: personalLoss,
      );
      _destructionMotion.forward(from: 0);
    }
    final newEvents = s.seed == oldWidget.state.seed
        ? s.events.skip(oldWidget.state.events.length).toList()
        : <MatchEvent>[];
    final rollIndex = newEvents.lastIndexWhere((event) => event is RollDice);
    final roll = rollIndex < 0 ? null : newEvents[rollIndex] as RollDice;
    final rolled =
        roll != null &&
        (!skipping ||
            (!widget.computerSeats.contains(s.active) &&
                !newEvents
                    .skip(rollIndex + 1)
                    .any((event) => event is EndTurn)));
    if (rolled) {
      _diceAnimationSerial++;
      _rollingDice = roll;
    } else if (s.seed != oldWidget.state.seed ||
        (skipping && roll != null) ||
        (widget.fastForwardingBots && !oldWidget.fastForwardingBots)) {
      _rollingDice = null;
    }
    if (!_canFastForward) _skipBotDice = false;
    if (rolled) {
      // Seven and rolls whose only matching tile is blocked have no production
      // token to paint. Do not schedule a 1.55-second invisible animation.
      final hasProducingTile =
          s.dice != null &&
          s.board.tiles.asMap().entries.any(
            (entry) =>
                entry.key != s.banditTile &&
                entry.value.productionNumber == s.dice,
          );
      if (hasProducingTile && !MediaQuery.disableAnimationsOf(context)) {
        _numberPulseController.forward(from: 0);
      } else {
        _numberPulseController.value = 1;
      }
    }
    final blockedTheft = s.events
        .skip(oldWidget.state.events.length)
        .any(
          (event) =>
              event is RespondTactical &&
              event.choice == TacticalChoice.intercept,
        );
    if ((rolled &&
            s.dice != null &&
            s.board.tiles[s.banditTile].productionNumber == s.dice) ||
        (blockedTheft && !skipping)) {
      _humiliatedBanditTile = s.banditTile;
      if (!MediaQuery.disableAnimationsOf(context)) {
        _banditBlockController.forward(from: 0);
      }
    }
    // Animate roads built by either a human or a computer. No game-state
    // changes are needed: this is purely visual, so replay stays deterministic.
    final additions = s.roads.keys.where(
      (id) => !oldWidget.state.roads.containsKey(id),
    );
    if (!skipping && additions.isNotEmpty) {
      _animatedRoad = additions.last;
      final old = oldWidget.state;
      final edge = old.topology.edges[_animatedRoad!];
      final owner = s.roads[_animatedRoad!];
      bool connected(int vertex) =>
          old.sites[vertex]?.owner == owner ||
          old.topology.vertices[vertex].edges.any(
            (id) => old.roads[id] == owner,
          );
      // Reveal outwards from the village or existing road network, rather
      // than arbitrarily following the topology's edge ID orientation.
      _animatedRoadStart = switch (true) {
        _ when old.pendingVillage == edge.b => edge.b,
        _ => switch (true) {
          _ when old.pendingVillage == edge.a => edge.a,
          _ => connected(edge.b) && !connected(edge.a) ? edge.b : edge.a,
        },
      };
      _roadController.forward(from: 0);
    }
    final previous = oldWidget.state;
    if (!skipping &&
        s.seed == previous.seed &&
        s.events.length > previous.events.length) {
      final holder = previous.crownRoadHolder;
      if (holder != null &&
          s.guards.entries.any(
            (entry) =>
                entry.value.owner != holder &&
                previous.guards[entry.key]?.owner != entry.value.owner,
          ) &&
          !MediaQuery.disableAnimationsOf(context)) {
        final route = MatchEngine.crownRoadPath(previous, holder);
        final vertices = {
          for (final id in route) ...[
            s.topology.edges[id].a,
            s.topology.edges[id].b,
          ],
        };
        final blockers = vertices.where(
          (v) =>
              s.guards[v] != null &&
              s.guards[v]!.owner != holder &&
              previous.guards[v]?.owner != s.guards[v]!.owner,
        );
        final blocker = blockers.firstOrNull;
        if (blocker != null) {
          final after = MatchEngine.crownRoad(s, holder);
          if (after < route.length) {
            _brokenRoadOwner = holder;
            _brokenRoadRoute = route;
            _roadBreakVertex = blocker;
            _roadBeforeBreak = route.length;
            _roadAfterBreak = after;
            _roadAwardLost = s.crownRoadHolder != holder;
            _roadBreakController.forward(from: 0);
          }
        }
      }
    }
    if (!skipping &&
        s.seed == oldWidget.state.seed &&
        s.events.length > oldWidget.state.events.length &&
        s.crownRoadHolder != null &&
        s.crownRoadHolder != oldWidget.state.crownRoadHolder) {
      _crownRoadWinner = s.crownRoadHolder;
      _crownRoadRoute = MatchEngine.crownRoadPath(s, s.crownRoadHolder!);
      if (!MediaQuery.disableAnimationsOf(context)) {
        _crownRoadController.forward(from: 0);
      } else {
        _crownRoadWinner = null;
      }
    }
    if (s.seed == oldWidget.state.seed &&
        s.invasions > oldWidget.state.invasions) {
      final fallenSites = oldWidget.state.sites.entries.where((site) {
        final after = s.sites[site.key];
        return after != null &&
            after.owner == site.value.owner &&
            after.structure.index < site.value.structure.index;
      }).toList();
      // When multiple cities collapse simultaneously, report the local
      // player's loss before an opponent's; do not hide their catastrophe.
      fallenSites.sort(
        (a, b) => (a.value.owner == viewerSeat ? 0 : 1).compareTo(
          b.value.owner == viewerSeat ? 0 : 1,
        ),
      );
      if (fallenSites.isNotEmpty) {
        final fallen = fallenSites.first.value;
        _fallenCityOwner = s.players[fallen.owner].id;
        _fallenCityVp = fallen.structure == Structure.capital ? 2 : 1;
        if (!MediaQuery.disableAnimationsOf(context)) {
          _cityFallController.forward(from: 0);
        } else {
          _cityFallController.value = .5;
        }
      }
    }
    if (oldWidget.state.turnSerial != s.turnSerial ||
        oldWidget.state.active != s.active ||
        oldWidget.state.actingSeat != s.actingSeat) {
      _secondsLeft = widget.onlineTurnSeconds ?? (widget.online ? 150 : 90);
      _expiredEventCount = null;
    }
    if (widget.onlineTurnSeconds != null) {
      _secondsLeft = widget.onlineTurnSeconds!;
    }
    if (_choosingCardTarget) {
      final index = _mapCardOptions.first.handIndex;
      final before = oldWidget.state.players[oldSeat].cards;
      final now = s.players[viewerSeat].cards;
      final stillHeld =
          oldSeat == viewerSeat &&
          oldWidget.state.seed == s.seed &&
          s.active == viewerSeat &&
          s.phase == MatchPhase.actions &&
          !s.blocksTurnForDiscard &&
          !s.pendingDiscards.containsKey(viewerSeat) &&
          s.tactical == null &&
          !widget.observing &&
          index >= 0 &&
          index < before.length &&
          index < now.length &&
          before[index].track == now[index].track &&
          before[index].index == now[index].index;
      if (stillHeld) {
        final onlineOptions = widget.onlineView?['options'] as Map?;
        _mapCardOptions = widget.online && onlineOptions != null
            ? [
                for (final raw in (onlineOptions['$index'] as List? ?? []))
                  RoomProtocol.eventFromJson(
                    Map<String, dynamic>.from(raw as Map),
                  ) as PlayStrategyCard,
              ]
            : MatchEngine.legalCardPlays(s, index);
      }
      if (!stillHeld || _mapCardOptions.isEmpty) {
        _mapCard = null;
        _mapCardOptions = const [];
      }
    }
    _refreshCardDraft(oldWidget, oldSeat);
    if (oldWidget.state.active != s.active ||
        oldWidget.state.phase != s.phase) {
      choice = _Move.inspect;
      selectedGuard = null;
    }
  }

  String get _instruction => switch (true) {
    _
        when widget.online &&
            widget.observing &&
            s.phase != MatchPhase.finished =>
      '',
    _ => switch (true) {
      _
          when s.pendingDiscards.containsKey(viewerSeat) ||
              s.blocksTurnForDiscard =>
        'Discard resources',
      _ => switch (true) {
        _ when s.tactical != null => 'A response is pending',
        _ => switch (s.phase) {
          MatchPhase.setupVillage =>
            s.setupStep < s.players.length
                ? 'Place your village'
                : 'Place your town',
          MatchPhase.setupRoad =>
            s.setupStep < s.players.length
                ? 'Connect your village'
                : 'Connect your town',
          MatchPhase.roll => '',
          MatchPhase.bandit => 'Move the Bandit',
          MatchPhase.invasion => 'Defend the realm',
          MatchPhase.finished =>
            '${s.players[MatchEngine.winner(s) ?? s.active].id} wins!',
          MatchPhase.actions => switch (move) {
            _Move.inspect => 'Shape your realm',
            _Move.village => 'Place a village',
            _Move.road => 'Build a road',
            _Move.upgrade => 'Upgrade a village',
            _Move.fortify => 'Fortify a Town or Capital',
            _Move.recruit => 'Recruit a Guard',
            _Move.activate => 'Activate a Guard',
            _Move.promote => 'Promote a Guard',
            _Move.guardMove =>
              selectedGuard == null ? 'Select a Guard' : 'Choose a destination',
            _Move.bandit => 'Move the Bandit',
          },
        },
      },
    },
  };

  String? get _waitingFeedback {
    final message = widget.waitingMessage;
    if (message == null ||
        (message.startsWith('Waiting for ') &&
            !message.startsWith('Waiting for the host to confirm'))) {
      return null;
    }
    return message;
  }

  String get _hint => switch (true) {
    _ when widget.fastForwardingBots && !isCompactLandscape(context) =>
      (widget.autoSkipBots &&
              s.phase != MatchPhase.setupVillage &&
              s.phase != MatchPhase.setupRoad
          ? ''
          : 'Fast-forwarding bots…'),
    _ => switch (true) {
      _
          when widget.online &&
              widget.observing &&
              s.phase != MatchPhase.finished =>
        _waitingFeedback ?? '',
      _ => switch (true) {
        _
            when s.pendingDiscards.containsKey(viewerSeat) ||
                s.blocksTurnForDiscard =>
          'Finish discarding before moving the Bandit',
        _ => switch (true) {
          _ when s.tactical != null =>
            'Resolve this response to continue the turn',
          _ => switch (s.phase) {
            MatchPhase.setupVillage =>
              'Tap a glowing junction · first placements are free',
            MatchPhase.setupRoad =>
              s.setupStep < s.players.length
                  ? 'Tap an edge beside your new village'
                  : 'Tap an edge beside your new town',
            MatchPhase.roll => '',
            MatchPhase.bandit => 'Tap another hex, then choose a neighbour',
            MatchPhase.invasion => 'Review the fleet and your shared defence',
            MatchPhase.finished =>
              '${s.balance.renownTarget} Renown · a realm to remember',
            MatchPhase.actions => switch (move) {
              _Move.road =>
                '${_costLabel(MatchEngine.effectiveRoadCost(s))} · tap a connected edge',
              _Move.village =>
                '${_costLabel(MatchEngine.villageCost)} · tap a glowing junction',
              _Move.fortify => 'Tap a highlighted Town or Capital',
              _Move.inspect => 'Build, trade or play a card',
              _ => 'Tap a glowing target on the map',
            },
          },
        },
      },
    },
  };

  @override
  void reassemble() {
    super.reassemble();
    FocusManager.instance.removeEarlyKeyEventHandler(_handleMainActionKey);
    FocusManager.instance.addEarlyKeyEventHandler(_handleMainActionKey);
  }

  KeyEventResult _handleMainActionKey(KeyEvent event) {
    final focusedContext = FocusManager.instance.primaryFocus?.context;
    if (!mounted ||
        event is! KeyDownEvent ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isShiftPressed ||
        ModalRoute.of(context)?.isCurrent != true ||
        focusedContext?.widget is EditableText ||
        focusedContext?.findAncestorWidgetOfExactType<EditableText>() != null ||
        _activeGameplayHint != null ||
        widget.suspended) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_discardComposerOpen) {
        _minimizeDiscard();
        return KeyEventResult.handled;
      }
      if (_cardComposerOpen) {
        _closeCard();
        return KeyEventResult.handled;
      }
      if (_hasActionSelection) {
        _cancelActionSelection();
        return KeyEventResult.handled;
      }
      if (_mobilePage == null && _matchOptions(context).isNotEmpty) {
        _openPlayerOptions();
        return KeyEventResult.handled;
      }
    }
    if (event.logicalKey != LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    final action = _turnActionCallback;
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, viewport) => _buildMatch(context, viewport.maxWidth),
  );

  Widget _buildMatch(BuildContext context, double viewportWidth) {
    final phase = s.phase;
    final gameplayHint = _activeGameplayHint;
    final mobile = MediaQuery.sizeOf(context).width < 900;
    final portraitEmote =
        mobile &&
        MediaQuery.sizeOf(context).height > MediaQuery.sizeOf(context).width &&
        MediaQuery.sizeOf(context).width < 600;
    final emoteOnMap =
        portraitEmote &&
        _mobilePage == null &&
        (s.tactical == null || widget.observing || _reviewingFinishedMatch);
    final showEmote =
        !_resourceComposerOpen &&
        !widget.archivedReplay &&
        (_showingFinale ||
            !mobile ||
            (_mobilePage == null && (!portraitEmote || emoteOnMap)));
    final desktopWidths = mobile ? null : _desktopPlayerWidths(context);
    final playerWidth =
        desktopWidths?.fold<double>(0, (sum, width) => sum + width + 6) ?? 0;
    final tableWidth =
        8 + playerWidth + _raidHudMaxWidth + 2 * _desktopRaidMargin + 6;
    final availableWidth =
        viewportWidth - MediaQuery.paddingOf(context).horizontal;
    final raidInPlayerBar =
        !mobile && availableWidth >= tableWidth + _emoteControlWidth;
    return PopScope(
      canPop: !_resourceComposerOpen && (!mobile || _mobilePage == null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _discardComposerOpen) {
          _minimizeDiscard();
        } else if (!didPop && _tradeComposerOpen) {
          _closeTrade();
        } else if (!didPop && _cardComposerOpen) {
          _closeCard();
        } else if (!didPop && mobile && _mobilePage != null) {
          _backMobile();
        }
      },
      child: Material(
        color: gameColor(context, const Color(0xff101e25)),
        child: Stack(
          children: [
            SafeArea(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  return Column(
                    children: [
                      if ((!mobile || _mobilePage == null) &&
                          (!_resourceComposerOpen || bounds.maxHeight >= 600))
                        Stack(
                          alignment: Alignment.centerRight,
                          children: [
                            _playerBar(
                              bounds.maxHeight,
                              desktopWidths: desktopWidths,
                              raidInPlayerBar: raidInPlayerBar,
                            ),
                            if (!mobile && showEmote) _emoteAnchorTarget(),
                          ],
                        ),
                      Expanded(
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: LayoutBuilder(
                                key: _panelHintTarget,
                                builder: (context, bounds) {
                                  if (mobile) return _mobileLayout();
                                  final desktop =
                                      bounds.maxWidth >= 1200 &&
                                      bounds.maxHeight >= 550;
                                  final railWidth = desktop
                                      ? (bounds.maxWidth * .25).clamp(
                                          320.0,
                                          420.0,
                                        )
                                      : math.min(320.0, bounds.maxWidth * .48);
                                  return Column(
                                    children: [
                                      Expanded(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Expanded(
                                              child: _map(
                                                showRaidHud: !raidInPlayerBar,
                                              ),
                                            ),
                                            SizedBox(
                                              width: railWidth,
                                              child: Material(
                                                color: gameColor(
                                                  context,
                                                  const Color(0xff182a31),
                                                ),
                                                child: Column(
                                                  children: [
                                                    if (s.tactical == null ||
                                                        widget.observing)
                                                      _tabs(),
                                                    Expanded(
                                                      child:
                                                          s.tactical != null &&
                                                              !widget.observing
                                                          ? TacticalPanel(
                                                              state: s,
                                                              onEvent: send,
                                                              online:
                                                                  widget.online,
                                                            )
                                                          : _actionTabView(
                                                              (tab) =>
                                                                  _desktopActionPanel(
                                                                    phase,
                                                                    tab,
                                                                  ),
                                                            ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      _desktopFooter(railWidth),
                                    ],
                                  );
                                },
                              ),
                            ),
                            Positioned.fill(
                              child: BotTurnTransition(
                                state: s,
                                viewerSeat: viewerSeat,
                                computerSeats: widget.computerSeats,
                                enabled:
                                    widget.autoSkipBots &&
                                    !widget.archivedReplay,
                                skipping: widget.fastForwardingBots,
                                interrupted:
                                    _destruction != null ||
                                    s.pendingDiscards.containsKey(viewerSeat) ||
                                    s.tactical?.responder == viewerSeat ||
                                    (s.phase == MatchPhase.invasion &&
                                        s.active == viewerSeat),
                              ),
                            ),
                            // Keep the roll above the changing turn layout so a
                            // bot-to-human handoff cannot remount its animation.
                            Positioned.fill(
                              child: ValueListenableBuilder<RollDice?>(
                                valueListenable: _diceRoll,
                                builder: (context, dice, _) {
                                  if (dice == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return IgnorePointer(
                                    key: ValueKey(
                                      'dice-overlay-$_diceAnimationSerial',
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, bounds) {
                                        final width = bounds.maxWidth;
                                        final rail = switch (true) {
                                          _ when mobile => 0.0,
                                          _ =>
                                            width >= 1200 &&
                                                    bounds.maxHeight >= 550
                                                ? (width * .25).clamp(
                                                    320.0,
                                                    420.0,
                                                  )
                                                : math.min(320.0, width * .48),
                                        };
                                        return Padding(
                                          padding: EdgeInsets.only(right: rail),
                                          child: RepaintBoundary(
                                            child: DiceRoll(
                                              first: dice.first,
                                              second: dice.second,
                                              onComplete: () {
                                                if (mounted &&
                                                    identical(
                                                      _rollingDice,
                                                      dice,
                                                    )) {
                                                  _rollingDice = null;
                                                  _scheduleIncomingTrade();
                                                }
                                              },
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                },
                              ),
                            ),
                            Positioned(
                              top: 4,
                              left: mobile ? 12 : 132,
                              right: switch (true) {
                                _ when mobile => 12,
                                _ =>
                                  132 +
                                      (switch (true) {
                                        _ when mobile => 0,
                                        _ =>
                                          MediaQuery.sizeOf(context).width >=
                                                      1200 &&
                                                  MediaQuery.sizeOf(context)
                                                              .height -
                                                          MediaQuery.paddingOf(
                                                            context,
                                                          ).vertical -
                                                          160 -
                                                          _instructionHeight >=
                                                      550
                                              ? (MediaQuery.sizeOf(context)
                                                            .width *
                                                        .25)
                                                    .clamp(320.0, 420.0)
                                              : math.min(
                                                  320.0,
                                                  MediaQuery.sizeOf(context)
                                                          .width *
                                                      .48,
                                                ),
                                      }),
                              },
                              child: Center(
                                child: MatchActivity(
                                  key: const ValueKey('top-reaction-toast'),
                                  emoteLog: widget.networkEmoteLog,
                                  toastAnchor: _toastAnchor,
                                  toastColumn: _toastColumn,
                                  toastColor: (seat) => gameColor(
                                    context,
                                    seatColors[seat % seatColors.length],
                                  ),
                                  fastForwardingBots: widget.fastForwardingBots,
                                  state: s,
                                  viewerSeat: viewerSeat,
                                  computerSeats: widget.computerSeats,
                                  showEmotes: !_showingFinale,
                                  emote: _currentEmote,
                                  emoteSerial: _currentEmoteSerial,
                                  emoteSeat: widget.networkEmoteSeat,
                                  networkEmotes: widget.online,
                                ),
                              ),
                            ),
                            if (_resourceComposerOpen)
                              Positioned.fill(
                                child: Stack(
                                  children: [
                                    ModalBarrier(
                                      key: const ValueKey(
                                        'resource-sheet-barrier',
                                      ),
                                      dismissible: true,
                                      onDismiss: () {
                                        if (_discardComposerOpen) {
                                          _minimizeDiscard();
                                        } else if (_tradeComposerOpen) {
                                          _closeTrade();
                                        } else if (_cardComposerOpen) {
                                          _closeCard();
                                        }
                                      },
                                    ),
                                    Align(
                                      alignment: Alignment.bottomCenter,
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 680,
                                        ),
                                        child: TweenAnimationBuilder<double>(
                                          key: ValueKey(switch (true) {
                                            _ when _discardComposerOpen =>
                                              'discard-sheet-entrance',
                                            _ when _tradeComposerOpen =>
                                              'trade-sheet-entrance',
                                            _ => 'card-sheet-entrance',
                                          }),
                                          tween: Tween(begin: 1, end: 0),
                                          duration:
                                              MediaQuery.disableAnimationsOf(
                                                context,
                                              )
                                              ? Duration.zero
                                              : const Duration(
                                                  milliseconds: 250,
                                                ),
                                          curve: Curves.easeOutCubic,
                                          builder: (context, offset, child) =>
                                              ClipRect(
                                                clipBehavior: offset == 0
                                                    ? Clip.none
                                                    : Clip.hardEdge,
                                                child: FractionalTranslation(
                                                  translation: Offset(
                                                    0,
                                                    offset,
                                                  ),
                                                  child: child,
                                                ),
                                              ),
                                          child: switch (true) {
                                            _ when _discardComposerOpen =>
                                              _discardTopPanel(),
                                            _ when _tradeComposerOpen =>
                                              _tradeTopPanel(),
                                            _ => _cardTopPanel(),
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      _resourceTray(anchorHarvest: true),
                    ],
                  );
                },
              ),
            ),
            if (!widget.fastForwardingBots)
              Positioned.fill(
                child: ValueListenableBuilder<RollDice?>(
                  valueListenable: _diceRoll,
                  builder: (context, dice, _) => ResourceHarvest(
                    state: s,
                    seat: viewerSeat,
                    anchors: _resourceAnchors,
                    deferAnimation: dice != null,
                  ),
                ),
              ),
            if (_discardMinimized && s.pendingDiscards.containsKey(viewerSeat))
              Positioned(
                top: MediaQuery.paddingOf(context).top + 106,
                right: 10,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('restore-discard'),
                  onPressed: () => setState(() => _discardMinimized = false),
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: ValueListenableBuilder<int>(
                    valueListenable: _discardClock,
                    builder: (context, seconds, _) =>
                        Text('Discard · ${seconds}s'),
                  ),
                ),
              ),
            if (showEmote && mobile && !emoteOnMap && !_resourceComposerOpen)
              Positioned(
                // The React control must never cover the mobile tabs.
                top: MediaQuery.paddingOf(context).top + 2,
                right: 1,
                child: _emoteAnchorTarget(),
              ),
            if (_choosingCardTarget && !_resourceComposerOpen && !mobile)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 94,
                right: 6,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: _cardTargetBar(),
                ),
              ),
            if (_fallenCityOwner != null)
              Positioned.fill(child: IgnorePointer(child: _cityFallOverlay())),
            if (_brokenRoadOwner != null)
              Positioned.fill(child: IgnorePointer(child: _roadBreakOverlay())),
            if (_crownRoadWinner != null)
              Positioned.fill(child: IgnorePointer(child: _crownRoadOverlay())),
            if (gameplayHint != null && !_resourceComposerOpen)
              Positioned.fill(
                child: BlockSemantics(
                  child: _gameplayHint(mobile, gameplayHint),
                ),
              ),
            if (_showingFinale)
              Positioned.fill(
                key: ValueKey('match-finale-overlay-${s.seed}'),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _finishOverlay(),
                    Positioned.fill(
                      child: MatchActivity(
                        emotesOnly: true,
                        state: s,
                        viewerSeat: viewerSeat,
                        computerSeats: widget.computerSeats,
                        emote: _currentEmote,
                        emoteSerial: _currentEmoteSerial,
                        emoteSeat: widget.networkEmoteSeat,
                        networkEmotes: widget.online,
                      ),
                    ),
                  ],
                ),
              ),
            if (showEmote && (gameplayHint == null || _showingFinale))
              Positioned.fill(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: CompositedTransformFollower(
                    link: _emoteAnchor,
                    showWhenUnlinked: false,
                    child: _emoteButton(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _developmentEffect(MatchState s, StrategyDeck track, int tier) {
    final basic = track.sourceLand.produces!.displayName;
    final commodity = track.commodity.displayName;
    final balance = s.balance;
    final capstone = balance.capstoneBasicBonus == 0
        ? 'Convert a second $basic to $commodity.'
        : 'Produce 1 extra $basic per Town or Capital harvest.';

    return switch ((track, tier)) {
      (_, 1) => 'Towns and Capitals produce 1 $commodity in place of 1 $basic.',
      (StrategyDeck.innovation, 2) when balance.stoneworksTier == 2 =>
        'Build roads for 1 wood each.',
      (StrategyDeck.innovation, 2) => 'Unlock tier 2 Innovation draws.',
      (StrategyDeck.innovation, 3) =>
        '${balance.stoneworksTier == 3 ? 'Build roads for 1 wood each. ' : ''}Drought relief starts after 2 dry rolls${balance.reworkedRealmRewards ? ' regardless of your Renown' : ''}.${balance.realmRebalance ? ' Safe hand size +2.' : ''}',
      (StrategyDeck.innovation, 4) =>
        balance.reworkedRealmRewards
            ? 'Get up to 2 of your scarcest basic resource in stock as drought relief.'
            : 'Drought relief gives your scarcest basic resource in stock.',
      (StrategyDeck.innovation, 5) =>
        '${balance.realmRebalance ? '+1 Renown. ' : ''}+1 invasion defence. $capstone',
      (StrategyDeck.commerce, 2) => '${balance.marketRate}:1 bank trades.',
      (StrategyDeck.commerce, 3) =>
        balance.reworkedRealmRewards
            ? 'Get 2 when trading for paper, cloth or coin. Safe hand size +2.'
            : 'Get 2 cloth when trading for cloth. Safe hand size +2.',
      (StrategyDeck.commerce, 4) => '${balance.guildRate}:1 bank trades.',
      (StrategyDeck.commerce, 5) =>
        balance.reworkedRealmRewards
            ? '+1 Renown. $capstone'
            : 'Get ${balance.bazaarGoods} goods per bank trade. $capstone',
      (StrategyDeck.governance, 2) => '+1 invasion defence.',
      (StrategyDeck.governance, 3) =>
        'Protect hand goods from raids. Safe hand size +2.',
      (StrategyDeck.governance, 4) =>
        'Recruit Guards for 1 sheep each.${balance.realmRebalance ? ' Activate Guards for free.' : ''}',
      (StrategyDeck.governance, 5) =>
        '${balance.realmRebalance ? '+1 Renown. ' : ''}+1 more invasion defence. $capstone',
      _ => throw StateError('Invalid development tier: $tier'),
    };
  }

  String _upgradeCostLabel() {
    final rebuilding = s.sites.entries.any(
      (entry) =>
          entry.value.owner == viewerSeat &&
          entry.value.structure == Structure.village &&
          s.reaverScars.contains(entry.key),
    );
    return 'Town: ${_costLabel(MatchEngine.townCost)}\n'
        'Capital: ${_costLabel(MatchEngine.capitalCost)}'
        '${rebuilding ? '\nRebuild: ${_costLabel(MatchEngine.rebuildCost)}' : ''}';
  }

  String _costLabel(Map<Resource, int> cost) =>
      cost.entries.map((e) => '${e.value} ${e.key.displayName}').join(' · ');
}
