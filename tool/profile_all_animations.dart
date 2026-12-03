// Run on a real engine: flutter run -d linux --profile -t tool/profile_all_animations.dart
// Deterministic presentation fixtures, plus the real offline app controller.
// Mock preferences prevent reading or overwriting a player's saved game.
// --dart-define=AUDIT_TARGET=network runs alternating network decode A/B trials.
// --dart-define=AUDIT_TARGET=trade repeats accepted-trade profiling.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:stone_and_banner/engine/advanced.dart';
import 'package:stone_and_banner/engine/game.dart';
import 'package:stone_and_banner/engine/cards.dart';
import 'package:stone_and_banner/network/room_protocol.dart';
import 'package:stone_and_banner/network/p2p_room.dart';
import 'package:stone_and_banner/network/p2p_links.dart';
import 'package:stone_and_banner/network/room_host.dart';
import 'package:stone_and_banner/network/lan_host_native.dart';
import 'package:stone_and_banner/network/lan_client.dart';
import 'package:stone_and_banner/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/engine/board.dart';
import 'package:stone_and_banner/engine/match.dart';
import 'package:stone_and_banner/ui/match_screen.dart';
import 'package:stone_and_banner/ui/resource_icon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The benchmark must never read or write a real player's preferences.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({'gameplay_hints_enabled': false});
  await loadResourceIconPack(resourceIconStyle.value);
  await loadTabletopArt();
  runApp(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'NotoSans'),
      home: const _Scenario(),
    ),
  );
}

class _Scenario extends StatefulWidget {
  const _Scenario();
  @override
  State<_Scenario> createState() => _ScenarioState();
}

class _ScenarioState extends State<_Scenario> {
  late MatchState state;
  late MatchState base;
  int generation = 0;
  bool skip = false, online = false, undo = false, live = false;
  String? emote;
  int serial = 0;
  final captureKey = GlobalKey();
  final liveKey = GlobalKey();
  final timings = <ui.FrameTiming>[];
  @override
  void initState() {
    super.initState();
    base = MatchEngine.newGame(
      ['Ada', 'Ben', 'Cora', 'Dee'],
      804,
      cardDeckVersion: 4,
    );
    for (var i = 0; i < 8; i++) {
      base = MatchEngine.apply(
        base,
        PlaceVillage(MatchEngine.legalVertices(base).first),
      );
      base = MatchEngine.apply(
        base,
        PlaceRoad(MatchEngine.legalEdges(base).first),
      );
    }
    final players = base.players.toList();
    for (var i = 0; i < players.length; i++) {
      players[i] = players[i].copyWith(
        stores: {for (final r in Resource.values) r: 4},
      );
    }
    base = base.copyWith(phase: MatchPhase.actions, players: players);
    state = base;
    SchedulerBinding.instance.addTimingsCallback(timings.addAll);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(runScenario()),
    );
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(timings.addAll);
    super.dispose();
  }

  Future<void> delay(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));
  MatchState event(MatchState s, MatchEvent e) =>
      s.copyWith(events: [...s.events, e]);
  Future<void> reset(MatchState s, {bool network = false}) async {
    setState(() {
      generation++;
      state = s;
      skip = false;
      online = network;
      undo = false;
      emote = null;
      live = false;
    });
    await delay(1250);
  }

  Future<void> measure(
    String name,
    VoidCallback change, {
    int ms = 1800,
  }) async {
    timings.clear();
    final start = dev.Timeline.now;
    dev.Timeline.instantSync('AUDIT_START', arguments: {'scenario': name});
    setState(change);
    await delay(ms);
    final end = dev.Timeline.now;
    dev.Timeline.instantSync('AUDIT_END', arguments: {'scenario': name});
    // Flutter batches timings; drain the final batch and exclude frames from
    // preparation, even when they arrive after the trial has started.
    await delay(1100);
    final sample = timings.where((f) {
      final stamp = f.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      return stamp >= start && stamp < end;
    }).toList();
    report(name, sample, start, end);
    // Give the VM-service collector an idle window, rather than serializing
    // a multi-megabyte trace during the next animation.
    const captureDir = String.fromEnvironment('AUDIT_CAPTURE_DIR');
    if (captureDir.isNotEmpty) {
      final ack = File('$captureDir/$start.ack');
      final watch = Stopwatch()..start();
      while (!await ack.exists()) {
        if (watch.elapsed > const Duration(seconds: 15)) {
          throw StateError('Missing timeline capture acknowledgement: $start');
        }
        await delay(50);
      }
    }
  }

  Future<void> transition(
    String name,
    MatchState before,
    MatchState after, {
    int ms = 1800,
    bool network = false,
  }) async {
    await reset(before, network: network);
    await measure(name, () => state = after, ms: ms);
  }

  Future<void> waitFor(bool Function() ready) async {
    final clock = Stopwatch()..start();
    while (!ready()) {
      if (clock.elapsed > const Duration(seconds: 8)) {
        throw StateError('LAN benchmark timed out');
      }
      await delay(10);
    }
  }

  Future<void> liveLan() async {
    final room = HostedRoom.restored('AUDIT001', 4, base.board.seed, base.seed);
    for (final player in base.players) {
      room.join(player.id);
    }
    room.state = base.copyWith(phase: MatchPhase.roll);
    final server = await LanHostServer.start(
      bindAddress: '127.0.0.1',
      advertise: false,
      restoredRoom: room,
    );
    final clients = List.generate(4, (_) => LanRoomClient());
    void update() {
      final next = clients[0].game;
      if (next != null && mounted) setState(() => state = next);
    }

    try {
      for (var i = 0; i < clients.length; i++) {
        clients[i].resume(
          'ws://127.0.0.1:${server.port}/room',
          room.id,
          room.seats[i].token,
        );
      }
      await waitFor(() => clients.every((c) => c.game != null && !c.paused));
      await reset(clients[0].game!, network: true);
      final stableBoard = clients[0].game!.board;
      clients[0].addListener(update);
      var rolls = 0;
      for (var step = 0; step < 80 && rolls < 8; step++) {
        final current = room.state!;
        final client = clients[current.actingSeat];
        final next = MatchEngine.idleEvent(current);
        if (next == null) break;
        final version = room.version;
        await waitFor(
          () => clients.every((c) => c.version == version && !c.pending),
        );
        if (next is RollDice) {
          await measure('live LAN roll', () => client.dispatch(next), ms: 2400);
          rolls++;
        } else {
          await measure(
            'live LAN ${next.runtimeType}',
            () => client.dispatch(next),
            ms: 1200,
          );
        }
        await waitFor(
          () =>
              room.version > version &&
              clients.every((c) => c.version == room.version && !c.pending),
        );
        if (!identical(clients[0].game!.board, stableBoard)) {
          throw StateError('stale view');
        }
      }
      if (rolls != 8) throw StateError('Expected eight rolls, got $rolls');
      debugPrint('LAN_ROLLS $rolls');
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: .7);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${Directory.systemTemp.path}/sab-lan-proof.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    } finally {
      clients[0].removeListener(update);
      for (final client in clients) {
        client.dispose();
      }
      await server.close();
    }
  }

  Future<void> profileWebRtc() async {
    final host = P2pRoom(
      enableSignalling: false,
      botMoveDelay: const Duration(minutes: 5),
    );
    final guest = P2pRoom(enableSignalling: false);
    void update() {
      final next = guest.game;
      if (next != null && mounted) setState(() => state = next);
    }

    try {
      host.host('Ada', 3, 804);
      await host.invite();
      await guest.join('Ben', P2pLinks.parse(host.invitationLink!));
      await host.acceptAnswer(guest.answerLink!);
      await waitFor(() => guest.connected && host.players.length == 2);
      host.setBotCount(1);
      host.start();
      await waitFor(() => guest.game != null && !guest.paused);
      // Use a legal setup sequence, then benchmark the real guest transport.
      // ignore: invalid_use_of_visible_for_testing_member
      host.replaceHostStateForTest((initial) {
        var ready = initial;
        while (ready.phase == MatchPhase.setupVillage ||
            ready.phase == MatchPhase.setupRoad) {
          ready = MatchEngine.apply(ready, MatchEngine.idleEvent(ready)!);
        }
        return ready.copyWith(active: guest.seat, phase: MatchPhase.roll);
      });
      await waitFor(
        () =>
            guest.game?.phase == MatchPhase.roll &&
            guest.game?.active == guest.seat,
      );
      await reset(guest.game!, network: true);
      guest.addListener(update);
      final version = guest.version;
      await measure(
        'real WebRTC guest dice roll',
        () => guest.dispatch(const RollDice(1, 1)),
        ms: 3200,
      );
      await waitFor(() => guest.version > version && !guest.pending);
      if (guest.game?.rollCount != 1) {
        throw StateError('WebRTC roll was not committed');
      }
      debugPrint('WEBRTC_ROLL_COMMITTED');
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: .7);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      const captureDir = String.fromEnvironment('AUDIT_CAPTURE_DIR');
      await File('$captureDir/webrtc.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    } finally {
      guest.removeListener(update);
      guest.dispose();
      host.dispose();
    }
  }

  Future<void> profileHistory() async {
    // Deliberately synthetic long histories isolate serialization cost
    // without changing the rules or requiring hours of play.
    final long = base.copyWith(
      events: [...base.events, ...List.filled(2000, const EndTurn())],
    );
    for (var i = 0; i < 8; i++) {
      final legacy = i.isEven;
      await reset(base);
      await measure(legacy ? 'history legacy snapshot' : 'history direct snapshot', () {
        final watch = Stopwatch()..start();
        var fields = 0;
        for (var seat = 0; seat < long.players.length; seat++) {
          final Map<String, dynamic> snapshot;
          if (legacy) {
            snapshot =
                jsonDecode(MatchEngine.snapshot(long)) as Map<String, dynamic>;
            snapshot['events'] = <Object>[];
          } else {
            snapshot = MatchEngine.roomSnapshotData(long);
          }
          fields += snapshot.length;
        }
        watch.stop();
        debugPrint(
          'HISTORY_AB ${jsonEncode({'legacy': legacy, 'events': long.events.length, 'seats': long.players.length, 'microseconds': watch.elapsedMicroseconds, 'fields': fields})}',
        );
        state = event(
          base.copyWith(rollCount: base.rollCount + 1, dice: 8),
          const RollDice(3, 5),
        );
      }, ms: 1500);
    }
    await reset(base);
    setState(() => live = true);
    await delay(2000);
    final dynamic controller = liveKey.currentState;
    controller.ai.pause();
    controller.setState(() {
      controller.page = app.Page.board;
      controller.match = long;
      controller.aiSeats = <int>{};
    });
    await delay(1600);
    await measure(
      'actual app long-history autosave',
      () => controller.dispatch(const EndTurn()),
      ms: 2000,
    );
    controller.ai.pause();
  }

  Future<void> runScenario() async {
    await delay(1000);
    if (const String.fromEnvironment('AUDIT_TARGET') == 'webrtc') {
      await profileWebRtc();
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    if (const String.fromEnvironment('AUDIT_TARGET') == 'visibility') {
      await reset(base);
      await measure('hidden dice roll', () {
        state = event(
          base.copyWith(dice: 8, rollCount: base.rollCount + 1),
          const RollDice(3, 5),
        );
      }, ms: 2400);
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: .7);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      const captureDir = String.fromEnvironment('AUDIT_CAPTURE_DIR');
      await File('$captureDir/visibility.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    if (const String.fromEnvironment('AUDIT_TARGET') == 'history') {
      await profileHistory();
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    if (const String.fromEnvironment('AUDIT_TARGET') == 'lan') {
      await liveLan();
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    if (const String.fromEnvironment('AUDIT_TARGET') == 'handoff') {
      final bot = MatchEngine.apply(base, const EndTurn());
      var returned = bot;
      while (returned.active != base.active) {
        returned = MatchEngine.apply(
          returned.copyWith(phase: MatchPhase.actions),
          const EndTurn(),
        );
      }
      for (var i = 0; i < 8; i++) {
        await reset(base);
        setState(() {
          state = bot;
          skip = true;
        });
        await delay(500);
        await measure('bot handoff', () {
          state = returned;
          skip = false;
        }, ms: 1500);
      }
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    if (const String.fromEnvironment('AUDIT_TARGET') == 'network') {
      final before = base.copyWith(phase: MatchPhase.roll);
      final after = event(
        base.copyWith(dice: 8, rollCount: base.rollCount + 1),
        const RollDice(3, 5),
      );
      for (var i = 0; i < 14; i++) {
        final reuse = i.isOdd;
        final first = RoomProtocol.readView(RoomProtocol.view(before, 0));
        await reset(first, network: true);
        await measure(reuse ? 'network reuse' : 'network fresh', () {
          state = RoomProtocol.readView(
            RoomProtocol.view(after, 0),
            previous: reuse ? state : null,
          );
        }, ms: 3200);
      }
      await reset(
        RoomProtocol.readView(RoomProtocol.view(before, 0)),
        network: true,
      );
      setState(
        () => state = RoomProtocol.readView(
          RoomProtocol.view(after, 0),
          previous: state,
        ),
      );
      await delay(450);
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: .7);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${Directory.systemTemp.path}/sab-network-proof.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    if (const String.fromEnvironment('AUDIT_TARGET') == 'trade') {
      final offered = MatchEngine.apply(
        base,
        const ProposeTrade(1, Resource.wood, 1, Resource.wheat, 1),
      );
      final accepted = MatchEngine.apply(
        offered,
        RespondTrade(1, true, offerId: offered.offers.single.id),
      );
      for (var i = 0; i < 7; i++) {
        await transition('trade accepted', offered, accepted, ms: 2300);
      }
      await reset(offered);
      setState(() => state = accepted);
      await delay(450);
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: .7);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${Directory.systemTemp.path}/sab-trade-proof.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
      debugPrint('AUDIT_COMPLETE');
      return;
    }
    await measure('board entrance', () => generation++, ms: 1800);
    final site = base.sites.entries.firstWhere((x) => x.value.owner == 0).key;
    final free = base.topology.vertices
        .firstWhere((x) => !base.sites.containsKey(x.id))
        .id;
    final freeRoad = base.topology.edges
        .firstWhere((x) => !base.roads.containsKey(x.id))
        .id;
    final town = base.copyWith(
      sites: {...base.sites, site: const Site(0, Structure.town)},
    );
    final capital = town.copyWith(
      sites: {...town.sites, site: const Site(0, Structure.capital)},
    );
    await transition(
      'road construction',
      base,
      event(
        base.copyWith(roads: {...base.roads, freeRoad: 0}),
        PlaceRoad(freeRoad),
      ),
    );
    await transition(
      'village construction',
      base,
      event(
        base.copyWith(
          sites: {...base.sites, free: const Site(0, Structure.village)},
        ),
        PlaceVillage(free),
      ),
    );
    await transition('town upgrade', base, event(town, UpgradeSite(site)));
    await transition(
      'capital upgrade',
      town,
      event(capital, UpgradeSite(site)),
    );
    await transition(
      'fortify',
      town,
      event(town.copyWith(fortified: {site}), FortifyTown(site)),
    );
    final recruited = base.copyWith(
      guards: {site: const GuardPiece(0, GuardRank.sentinel, false, -1)},
    );
    final activated = recruited.copyWith(
      guards: {site: const GuardPiece(0, GuardRank.sentinel, true, -1)},
    );
    await transition(
      'guard recruit',
      base,
      event(recruited, RecruitGuard(site)),
    );
    await transition(
      'guard activate',
      recruited,
      event(activated, ActivateGuard(site)),
    );
    await transition(
      'guard promote',
      activated,
      event(
        activated.copyWith(
          guards: {site: const GuardPiece(0, GuardRank.warden, true, -1)},
        ),
        PromoteGuard(site),
      ),
    );
    await transition(
      'guard move',
      activated,
      event(
        activated.copyWith(
          guards: {free: const GuardPiece(0, GuardRank.sentinel, true, -1)},
        ),
        MoveGuard(site, free),
      ),
    );
    final tile = (base.banditTile + 1) % base.board.tiles.length;
    await transition(
      'bandit robbery',
      base,
      event(base.copyWith(banditTile: tile), MoveBandit(tile, victim: 1)),
    );
    final block = base.board.tiles.asMap().entries.firstWhere(
      (e) => e.value.productionNumber != null,
    );
    final blocked = base.copyWith(
      banditTile: block.key,
      phase: MatchPhase.roll,
    );
    final number = block.value.productionNumber!;
    final first = number > 6 ? 6 : 1;
    await transition(
      'blocked production dice',
      blocked,
      event(
        blocked.copyWith(
          dice: number,
          phase: MatchPhase.actions,
          rollCount: blocked.rollCount + 1,
        ),
        RollDice(first, number - first),
      ),
      ms: 3000,
    );
    final beforeRoll = base.copyWith(phase: MatchPhase.roll);
    final gained = base.players.toList();
    gained[0] = gained[0].copyWith(
      stores: {...gained[0].stores, Resource.brick: 6, Resource.wood: 6},
    );
    await transition(
      'dice and resource bounce',
      beforeRoll,
      event(
        base.copyWith(players: gained, dice: 8, rollCount: base.rollCount + 1),
        const RollDice(3, 5),
      ),
      ms: 3200,
    );
    final raid = town.copyWith(phase: MatchPhase.invasion, reaverPressure: 3);
    await transition(
      'raid and city collapse',
      raid,
      event(
        base.copyWith(
          invasions: raid.invasions + 1,
          lastInvasion: 'Town downgraded',
        ),
        const ResolveInvasion(),
      ),
      ms: 3300,
    );
    final held = base.players.toList();
    held[0] = held[0].copyWith(
      cards: [const HeldCard(StrategyDeck.commerce, 0, deckVersion: 4)],
    );
    final card = base.copyWith(players: held);
    await transition(
      'new card tab pulse',
      base,
      event(card, const DevelopTown(StrategyDeck.commerce)),
      ms: 2000,
    );
    await transition(
      'card play',
      card,
      event(base, const PlayStrategyCard(0)),
      ms: 1800,
    );
    for (final structure in Structure.values) {
      final victim = base.copyWith(
        sites: {...base.sites, free: Site(1, structure)},
      );
      final removed = victim.copyWith(
        sites: Map.of(victim.sites)..remove(free),
      );
      await transition(
        'destroy ${structure.name}',
        victim,
        event(removed, PlayStrategyCard(0, vertex: free, target: 1)),
        ms: 2300,
      );
      final annex = victim.copyWith(
        sites: {...victim.sites, free: Site(0, structure)},
      );
      await transition(
        'annex ${structure.name}',
        victim,
        event(annex, PlayStrategyCard(0, vertex: free, target: 1)),
        ms: 2300,
      );
    }
    final road = base.copyWith(roads: {...base.roads, freeRoad: 1});
    await transition(
      'destroy road',
      road,
      event(
        road.copyWith(roads: Map.of(road.roads)..remove(freeRoad)),
        PlayStrategyCard(0, vertex: freeRoad, target: 1),
      ),
      ms: 2300,
    );
    List<int>? walk(int vertex, List<int> path, Set<int> seen) {
      if (path.length == 5) return path;
      for (final id in base.topology.vertices[vertex].edges) {
        final e = base.topology.edges[id];
        final to = e.a == vertex ? e.b : e.a;
        if (seen.contains(to)) continue;
        final next = walk(to, [...path, id], {...seen, to});
        if (next != null) return next;
      }
      return null;
    }

    final route = walk(0, [], {0})!;
    final long = base.copyWith(
      sites: {},
      roads: {for (final r in route) r: 0},
      crownRoadHolder: 0,
    );
    final short = long.copyWith(
      roads: Map.of(long.roads)..remove(route.last),
      clearRoadHolder: true,
    );
    await transition(
      'crown road award',
      short,
      event(long, PlaceRoad(route.last)),
      ms: 4100,
    );
    final a = base.topology.edges[route[1]], b = base.topology.edges[route[2]];
    final blocker = {a.a, a.b}.intersection({b.a, b.b}).single;
    await transition(
      'crown road break',
      long,
      event(
        long.copyWith(
          clearRoadHolder: true,
          guards: {blocker: const GuardPiece(1, GuardRank.sentinel, true, 0)},
        ),
        MoveGuard(0, blocker),
      ),
      ms: 4100,
    );
    final offered = MatchEngine.apply(
      base,
      const ProposeTrade(1, Resource.wood, 1, Resource.wheat, 1),
    );
    await transition('trade offer', base, offered, ms: 2200);
    final accepted = MatchEngine.apply(
      offered,
      RespondTrade(1, true, offerId: offered.offers.single.id),
    );
    await transition('trade accepted', offered, accepted, ms: 2300);
    await transition(
      'trade rejected',
      offered,
      MatchEngine.apply(
        offered,
        RespondTrade(1, false, offerId: offered.offers.single.id),
      ),
      ms: 2300,
    );
    await transition(
      'bank exchange',
      base,
      event(base, const BankExchange(Resource.wood, Resource.ore)),
    );
    await reset(base);
    await measure('undo button', () => undo = true);
    await reset(base, network: true);
    await measure('remote emote', () {
      emote = '😎';
      serial++;
    });
    final bot = MatchEngine.apply(base, const EndTurn());
    await reset(base);
    await measure('bot progress', () {
      state = bot;
      skip = true;
    });
    var returned = bot;
    while (returned.active != base.active) {
      returned = MatchEngine.apply(
        returned.copyWith(phase: MatchPhase.actions),
        const EndTurn(),
      );
    }
    await measure('bot handoff', () {
      state = returned;
      skip = false;
    }, ms: 2400);
    final pubBefore = RoomProtocol.readView(RoomProtocol.view(beforeRoll, 0));
    final pubAfter = RoomProtocol.readView(
      RoomProtocol.view(event(base.copyWith(dice: 8), const RollDice(3, 5)), 0),
      previous: pubBefore,
    );
    await transition(
      'multiplayer received roll',
      pubBefore,
      pubAfter,
      network: true,
      ms: 3200,
    );
    for (final winner in [0, 1]) {
      final players = base.players.toList();
      players[winner] = players[winner].copyWith(
        guardianHonour:
            base.balance.renownTarget - MatchEngine.score(base, winner),
      );
      await transition(
        winner == 0 ? 'victory' : 'defeat',
        base,
        base.copyWith(players: players, phase: MatchPhase.finished),
        ms: 6000,
      );
    }
    await reset(base);
    // Exercise the real application controller, including reducer, autosave and bot decisions.
    setState(() => live = true);
    await delay(2000);
    final dynamic controller = liveKey.currentState;
    controller.ai.pause();
    controller.setState(() {
      controller.page = app.Page.board;
      controller.match = base;
      controller.aiSeats = <int>{1, 2, 3};
      controller.autoSkipBots = true;
    });
    await delay(1600);
    await measure(
      'actual app bot turn + autosave',
      () => controller.dispatch(const EndTurn()),
      ms: 8000,
    );
    controller.ai.pause();
    debugPrint('AUDIT_COMPLETE');
  }

  void report(String name, List<ui.FrameTiming> frames, int start, int end) {
    Map<String, num> stats(List<int> v) {
      v.sort();
      if (v.isEmpty) return {};
      return {
        'p95': v[((v.length - 1) * .95).round()] / 1000,
        'max': v.last / 1000,
        'over': v.where((x) => x > 16667).length,
        'over120': v.where((x) => x > 8333).length,
      };
    }

    final gaps = <int>[];
    for (var i = 1; i < frames.length; i++) {
      final gap =
          frames[i].timestampInMicroseconds(ui.FramePhase.vsyncStart) -
          frames[i - 1].timestampInMicroseconds(ui.FramePhase.vsyncStart);
      if (gap < 100000) gaps.add(gap);
    }
    debugPrint(
      'AUDIT ${jsonEncode({'name': name, 'startUs': start, 'endUs': end, 'frames': frames.length, 'build': stats(frames.map((f) => f.buildDuration.inMicroseconds).toList()), 'raster': stats(frames.map((f) => f.rasterDuration.inMicroseconds).toList()), 'total': stats(frames.map((f) => f.totalSpan.inMicroseconds).toList()), 'shortMissedVsync': gaps.where((x) => x > 25000).length})}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final VoidCallback? undoAction = undo ? () {} : null;
    return RepaintBoundary(
      key: captureKey,
      child: live
          ? app.StoneBannerApp(key: liveKey, randomizeTurnOrder: false)
          : Scaffold(
              body: MatchView(
                key: ValueKey(generation),
                state: state,
                visibleSeat: 0,
                onEvent: (_) {},
                onUndo: undoAction,
                computerSeats: const {1, 2, 3},
                fastForwardingBots: skip,
                autoSkipBots: true,
                observing: skip,
                online: online,
                networkEmote: emote,
                networkEmoteSeat: 1,
                networkEmoteSerial: serial,
                onHome: () {},
                onPlayAgain: () {},
              ),
            ),
    );
  }
}
