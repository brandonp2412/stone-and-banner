part of 'match_screen.dart';

extension _MatchBoardInteraction on _MatchViewState {
  void _chooseCardTarget(StrategyCard card, List<PlayStrategyCard> options) {
    if (widget.observing || s.active != viewerSeat || options.isEmpty) return;
    _updateView(() {
      final wasSelected =
          _choosingCardTarget &&
          _mapCardOptions.first.handIndex == options.first.handIndex;
      _clearActionSelection();
      if (!wasSelected) {
        _mapCard = card;
        _mapCardOptions = List.unmodifiable(options);
      }
      _mobilePage = null;
    });
  }

  Future<void> _tapCardTarget(Offset tap, Size size) async {
    final geometry = BoardGeometry(size);
    List<PlayStrategyCard> matches = [];
    if (_mapCardUsesRoads) {
      final edge = _roadNear(tap, geometry, _mapCardEdges);
      if (edge != null) {
        matches = _mapCardOptions.where((o) => o.vertex == edge).toList();
      }
    } else if (_mapCardUsesTiles) {
      for (final tile in _mapCardTiles) {
        if ((tap - geometry.tile(s.board.tiles[tile].position)).distance <=
            geometry.radius * .72) {
          matches = _mapCardOptions.where((o) => o.tile == tile).toList();
          break;
        }
      }
    } else {
      int? nearest;
      var distance = double.infinity;
      for (final vertex in _mapCardVertices) {
        final d = (tap - geometry.vertex(s.topology.vertices[vertex])).distance;
        if (d < distance) {
          distance = d;
          nearest = vertex;
        }
      }
      if (nearest != null && distance <= math.max(22, geometry.radius * .47)) {
        if (_mapCard?.power == CardPower.seizeGood) {
          final owner = s.sites[nearest]?.owner;
          matches = _mapCardOptions.where((o) => o.target == owner).toList();
        } else {
          matches = _mapCardOptions.where((o) => o.vertex == nearest).toList();
        }
      }
    }
    if (!mounted) return;
    if (matches.isEmpty) {
      _blockedAction('Choose a highlighted target for this card.');
      return;
    }
    PlayStrategyCard? selected;
    if (matches.length == 1) {
      final option = matches.single;
      final card = _mapCard;
      if (card != null && StrategyCards.isOffensive(card.power)) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => CompactAlertDialog(
            title: Text(card.name),
            content: Text(
              'Target: ${s.players[option.target!].id}. ${card.description}',
            ),
            actions: [
              Semantics(
                identifier: 'offensive-card-cancel',
                child: TextButton(
                  key: const ValueKey('offensive-card-cancel'),
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
              ),
              Semantics(
                identifier: 'offensive-card-confirm',
                child: FilledButton(
                  key: const ValueKey('offensive-card-confirm'),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Play card'),
                ),
              ),
            ],
          ),
        );
        if (confirmed == true) selected = option;
      } else {
        selected = option;
      }
    } else {
      final choices = {
        for (final option in matches)
          if (option.receive != null) option.receive!: option,
      };
      selected = await showDialog<PlayStrategyCard>(
        context: context,
        builder: (dialogContext) => CompactAlertDialog(
          title: Text('Play ${_mapCard?.name ?? 'card'}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Choose which resource to take:'),
              for (final entry in choices.entries)
                ListTile(
                  leading: ResourceIcon(entry.key, size: 24),
                  title: Text(entry.key.displayName),
                  onTap: () => Navigator.pop(dialogContext, entry.value),
                ),
            ],
          ),
        ),
      );
    }
    if (mounted &&
        selected != null &&
        _choosingCardTarget &&
        s.active == viewerSeat &&
        _mapCardOptions.any(
          (option) => mapEquals(option.toJson(), selected!.toJson()),
        )) {
      send(selected);
    }
  }

  int? _roadNear(Offset tap, BoardGeometry g, Iterable<int> edges) {
    int? closest;
    var distance = double.infinity;
    for (final id in edges) {
      final edge = s.topology.edges[id];
      final a = g.vertex(s.topology.vertices[edge.a]);
      final b = g.vertex(s.topology.vertices[edge.b]);
      final ab = b - a;
      final fraction =
          (((tap.dx - a.dx) * ab.dx + (tap.dy - a.dy) * ab.dy) /
                  (ab.dx * ab.dx + ab.dy * ab.dy))
              .clamp(0.0, 1.0);
      final d = (tap - (a + ab * fraction)).distance;
      if (d < distance) {
        distance = d;
        closest = id;
      }
    }
    return distance <= math.max(18, g.radius * .33) ? closest : null;
  }

  Future<void> _confirmRoad(int edge) async {
    if (!MatchEngine.legalRoad(s, edge)) return;
    final cost = _costLabel(MatchEngine.effectiveRoadCost(s));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => CompactAlertDialog(
        title: const Text('Build this road?'),
        content: ResourceLabel('Cost: $cost', showNames: true),
        actions: [
          TextButton(
            key: ValueKey('board-dialog-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Build road'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true && MatchEngine.legalRoad(s, edge)) {
      send(PlaceRoad(edge));
    }
  }

  Future<void> _offerRoadExtension() async {
    final available = MatchEngine.legalEdges(s).isNotEmpty;
    final choose = await showDialog<bool>(
      context: context,
      builder: (context) => CompactAlertDialog(
        title: const Text('Extend your road?'),
        content: ResourceLabel(
          'Cost: ${_costLabel(MatchEngine.effectiveRoadCost(s))}',
          showNames: true,
        ),
        actions: [
          TextButton(
            key: ValueKey('board-dialog-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: ValueKey('road-choose-location'),
            onPressed: () {
              if (available) {
                Navigator.pop(context, true);
              } else {
                _blockedAction(
                  'No connected road sites are available for this build.',
                  from: context,
                );
              }
            },
            child: const Text('Choose location'),
          ),
        ],
      ),
    );
    if (mounted && choose == true && s.phase == MatchPhase.actions) {
      _updateView(() => choice = _Move.road);
    }
  }

  int? _ownedTownOrCapitalAt(Offset point, BoardGeometry geometry) {
    if (s.phase != MatchPhase.actions || s.active != viewerSeat) return null;
    int? nearest;
    var distance = double.infinity;
    for (final entry in s.sites.entries) {
      if (entry.value.owner != viewerSeat ||
          entry.value.structure == Structure.village) {
        continue;
      }
      final anchor = geometry.vertex(s.topology.vertices[entry.key]);
      final bounds = _siteSpriteBounds(geometry, anchor, entry.value);
      if (!bounds
          .inflate(math.max(10, geometry.radius * .18))
          .contains(point)) {
        continue;
      }
      final d = (point - bounds.center).distance;
      if (d < distance) {
        distance = d;
        nearest = entry.key;
      }
    }
    return nearest;
  }

  int? _ownedVillageAt(Offset point, BoardGeometry geometry) {
    int? nearest;
    var distance = double.infinity;
    for (final entry in s.sites.entries) {
      if (entry.value.owner != viewerSeat ||
          entry.value.structure != Structure.village) {
        continue;
      }
      final anchor = geometry.vertex(s.topology.vertices[entry.key]);
      final bounds = _siteSpriteBounds(geometry, anchor, entry.value);
      final d = (point - anchor).distance;
      if ((bounds
                  .inflate(math.max(10, geometry.radius * .18))
                  .contains(point) ||
              d <= math.max(24, geometry.radius * .38)) &&
          d < distance) {
        nearest = entry.key;
        distance = d;
      }
    }
    return nearest;
  }

  bool _canMoveGuard(int vertex) {
    final guard = s.guards[vertex];
    return s.phase == MatchPhase.actions &&
        s.active == viewerSeat &&
        !widget.observing &&
        guard != null &&
        guard.owner == viewerSeat &&
        guard.active &&
        guard.actedTurn != s.turnSerial &&
        MatchEngine.legalGuardDestinations(s, vertex).isNotEmpty;
  }

  Future<void> _openBuildingOptions(int vertex) async {
    if (s.active != viewerSeat || s.phase != MatchPhase.actions) return;
    final site = s.sites[vertex];
    if (site?.owner != viewerSeat) return;
    if (site!.structure == Structure.town) {
      await _showTownOptions(vertex);
      return;
    }
    if (!MatchEngine.legalFort(s, vertex)) return;
    final building = site.structure.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => CompactAlertDialog(
        title: Text('Reinforce $building?'),
        content: ResourceLabel(
          'Cost: ${_costLabel(MatchEngine.fortCost)}',
          showNames: true,
        ),
        actions: [
          TextButton(
            key: ValueKey('board-dialog-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-reinforcement'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reinforce'),
          ),
        ],
      ),
    );
    if (mounted &&
        confirmed == true &&
        s.active == viewerSeat &&
        MatchEngine.legalFort(s, vertex)) {
      send(FortifyTown(vertex));
    }
  }

  Future<void> _showTownOptions(int vertex) async {
    final fortified = s.fortified.contains(vertex);
    final event = await showDialog<MatchEvent>(
      context: context,
      builder: (context) => CompactAlertDialog(
        title: const Text('Town'),
        backgroundColor: gameColor(
          context,
          const Color(0xff24211b),
          light: const Color(0xfffffaf2),
        ),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _junctionBuildChoice(
                key: const ValueKey('upgrade-town-to-capital'),
                title: 'Upgrade to Capital',
                icon: Icons.location_city,
                cost: MatchEngine.capitalCost,
                primary: true,
                onPressed: () {
                  if (MatchEngine.legalUpgrade(s, vertex)) {
                    Navigator.pop(context, UpgradeSite(vertex));
                  } else {
                    _blockedAction(
                      'You need enough goods to upgrade this town.',
                      from: context,
                    );
                  }
                },
              ),
              const SizedBox(height: 8),
              _junctionBuildChoice(
                key: const ValueKey('confirm-reinforcement'),
                title: fortified ? 'Already fortified' : 'Fortify Town',
                icon: Icons.shield_outlined,
                cost: fortified ? const {} : MatchEngine.fortCost,
                primary: false,
                onPressed: () {
                  if (MatchEngine.legalFort(s, vertex)) {
                    Navigator.pop(context, FortifyTown(vertex));
                  } else {
                    _blockedAction(
                      s.fortified.contains(vertex)
                          ? 'This town is already fortified.'
                          : 'You need enough goods to fortify this town.',
                      from: context,
                    );
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: ValueKey('board-dialog-cancel'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || s.active != viewerSeat) return;
    if (event is UpgradeSite && MatchEngine.legalUpgrade(s, vertex) ||
        event is FortifyTown && MatchEngine.legalFort(s, vertex)) {
      send(event!);
    }
  }

  String? _boardHover(Offset point, Size size) {
    if (widget.observing ||
        s.tactical != null ||
        s.pendingDiscards.isNotEmpty) {
      return null;
    }
    final g = BoardGeometry(size);
    if (_choosingCardTarget) {
      if (_mapCardUsesRoads && _roadNear(point, g, _mapCardEdges) != null) {
        return 'Play ${_mapCard!.name} · build this road';
      }
      if (_mapCardUsesTiles &&
          _mapCardTiles.any(
            (tile) =>
                (point - g.tile(s.board.tiles[tile].position)).distance <
                g.radius * .72,
          )) {
        return 'Play ${_mapCard!.name} on this hex';
      }
      if (_mapCardVertices.any(
        (v) =>
            (point - g.vertex(s.topology.vertices[v])).distance <
            math.max(22, g.radius * .47),
      )) {
        return 'Play ${_mapCard!.name} at this junction';
      }
      return null;
    }
    if (move == _Move.road) {
      return switch (true) {
        _ when _roadNear(point, g, availableTargets) == null => null,
        _ =>
          s.phase == MatchPhase.setupRoad
              ? 'Place starting road · free'
              : 'Build road · ${_costLabel(MatchEngine.effectiveRoadCost(s))}',
      };
    }
    if (move == _Move.bandit) {
      for (final id in availableTargets) {
        if ((point - g.tile(s.board.tiles[id].position)).distance < g.radius) {
          return 'Move Bandit here · click to choose a neighbour';
        }
      }
      return null;
    }
    if (move != _Move.inspect) {
      final radius = math.max(
        30,
        g.radius * (move == _Move.village || move == _Move.upgrade ? .5 : .45),
      );
      for (final id in availableTargets) {
        if ((point - g.vertex(s.topology.vertices[id])).distance <= radius) {
          return '$_instruction · click to select';
        }
      }
      return null;
    }
    if (s.phase != MatchPhase.actions) return null;
    final reinforcement = _ownedTownOrCapitalAt(point, g);
    if (reinforcement != null) {
      final structure = s.sites[reinforcement]!.structure;
      if (structure == Structure.town) {
        return 'Town · click to upgrade or fortify';
      }
      final name = structure.name;
      if (s.fortified.contains(reinforcement)) {
        return 'Already reinforced $name';
      }
      return MatchEngine.legalFort(s, reinforcement)
          ? 'Reinforce $name · ${_costLabel(MatchEngine.fortCost)}'
          : 'Reinforce $name · not enough resources';
    }
    for (final id in s.guards.keys) {
      if ((point - g.vertex(s.topology.vertices[id])).distance <=
          math.max(22, g.radius * .35)) {
        final actions = [
          if (MatchEngine.legalActivate(s, id)) 'activate',
          if (MatchEngine.legalPromote(s, id)) 'upgrade',
          if (_canMoveGuard(id)) 'move',
        ];
        return actions.isEmpty
            ? 'Inspect Guard · click for details'
            : 'Inspect Guard · ${actions.join(' or ')} available';
      }
    }
    final village = _ownedVillageAt(point, g);
    if (village != null) {
      return MatchEngine.legalUpgrades(s).contains(village)
          ? 'Upgrade village · ${_upgradeCostLabel()}'
          : 'Village · not enough resources to upgrade';
    }
    for (final id in {
      ...MatchEngine.legalVertices(s),
      ...MatchEngine.legalUpgrades(s),
      for (var v = 0; v < s.topology.vertices.length; v++)
        if (MatchEngine.legalRecruit(s, v)) v,
    }) {
      if ((point - g.vertex(s.topology.vertices[id])).distance <=
          math.min(18, g.radius * .3)) {
        return switch (true) {
          _ when s.sites.containsKey(id) =>
            'Upgrade village · ${_upgradeCostLabel()}',
          _ =>
            MatchEngine.legalVillage(s, id)
                ? 'Build a village · ${_costLabel(MatchEngine.villageCost)}'
                : 'Build Guard · ${_costLabel(MatchEngine.recruitCost)}',
        };
      }
    }
    final road = _roadNear(point, g, [
      ...MatchEngine.legalEdges(s),
      for (final entry in s.roads.entries)
        if (entry.value == s.active) entry.key,
    ]);
    if (road == null) return null;
    return s.roads[road] == s.active
        ? 'Extend your road · click to see options'
        : 'Build road · ${_costLabel(MatchEngine.effectiveRoadCost(s))}';
  }

  Future<void> tapBoard(Offset tap, Size size) async {
    final reason = _turnBlockReason;
    if (reason != null && (move != _Move.inspect || _choosingCardTarget)) {
      _blockedAction(reason);
      return;
    }
    if (s.pendingDiscards.isNotEmpty) return;
    if (_choosingCardTarget) {
      await _tapCardTarget(tap, size);
      return;
    }
    final g = BoardGeometry(size);
    if (move == _Move.village || move == _Move.upgrade) {
      final legal = move == _Move.village
          ? MatchEngine.legalVertices(s)
          : MatchEngine.legalUpgrades(s);
      int? best;
      var distance = double.infinity;
      for (final id in legal) {
        final d = (tap - g.vertex(s.topology.vertices[id])).distance;
        if (d < distance) {
          distance = d;
          best = id;
        }
      }
      if (best != null && distance <= math.max(30, g.radius * .5)) {
        send(move == _Move.village ? PlaceVillage(best) : UpgradeSite(best));
      } else {
        _blockedAction(
          legal.isEmpty
              ? 'No legal sites are available for this build.'
              : 'Choose a highlighted site.',
        );
      }
    } else if (move == _Move.road) {
      final best = _roadNear(tap, g, MatchEngine.legalEdges(s));
      if (best != null) {
        send(PlaceRoad(best));
      } else {
        _blockedAction('Choose a connected road site you can afford.');
      }
    } else if ({
      _Move.fortify,
      _Move.recruit,
      _Move.activate,
      _Move.promote,
      _Move.guardMove,
    }.contains(move)) {
      final legal = switch (move) {
        _Move.fortify => [
          for (final v in s.sites.keys)
            if (MatchEngine.legalFort(s, v)) v,
        ],
        _Move.recruit => [
          for (var v = 0; v < s.topology.vertices.length; v++)
            if (MatchEngine.legalRecruit(s, v)) v,
        ],
        _Move.activate => [
          for (final v in s.guards.keys)
            if (MatchEngine.legalActivate(s, v)) v,
        ],
        _Move.promote => [
          for (final v in s.guards.keys)
            if (MatchEngine.legalPromote(s, v)) v,
        ],
        _Move.guardMove =>
          selectedGuard == null
              ? [
                  for (final v in s.guards.keys)
                    if (s.guards[v]!.owner == s.active &&
                        s.guards[v]!.active &&
                        s.guards[v]!.actedTurn != s.turnSerial &&
                        MatchEngine.legalGuardDestinations(s, v).isNotEmpty)
                      v,
                ]
              : MatchEngine.legalGuardDestinations(s, selectedGuard!),
        _ => <int>[],
      };
      int? best;
      var distance = double.infinity;
      for (final v in legal) {
        final d = (tap - g.vertex(s.topology.vertices[v])).distance;
        if (d < distance) {
          distance = d;
          best = v;
        }
      }
      if (best == null || distance > math.max(22, g.radius * .45)) {
        _blockedAction(
          legal.isEmpty
              ? 'No legal targets are available for this action.'
              : 'Choose a highlighted target.',
        );
        return;
      }
      switch (move) {
        case _Move.fortify:
          send(FortifyTown(best));
          break;
        case _Move.recruit:
          send(RecruitGuard(best));
          break;
        case _Move.activate:
          send(ActivateGuard(best));
          break;
        case _Move.promote:
          send(PromoteGuard(best));
          break;
        case _Move.guardMove:
          if (selectedGuard == null) {
            _updateView(() => selectedGuard = best);
          } else {
            send(MoveGuard(selectedGuard!, best));
          }
          break;
        default:
          break;
      }
    } else if (move == _Move.bandit) {
      var best = -1;
      var distance = double.infinity;
      for (var i = 0; i < s.board.tiles.length; i++) {
        if (i == s.banditTile) continue;
        final d = (tap - g.tile(s.board.tiles[i].position)).distance;
        if (d < distance) {
          distance = d;
          best = i;
        }
      }
      if (best == -1 || distance >= g.radius) {
        _blockedAction('Choose a tile to rob first.');
        return;
      }
      final victims = widget.online
          ? ((widget.onlineView?["victims"] as Map?)?["$best"] as List?)
                    ?.cast<int>() ??
                <int>[]
          : MatchEngine.banditVictims(s, best);
      if (victims.isEmpty) {
        send(MoveBandit(best));
      } else {
        final chosen = await showDialog<int>(
          context: context,
          barrierDismissible: true,
          builder: (context) => CompactAlertDialog(
            title: const Text('Bandit · choose who to rob'),
            content: const Text(
              'Choose a neighbour. The good is drawn from their hand using the saved seed.',
            ),
            actions: [
              TextButton(
                key: ValueKey('board-dialog-cancel'),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              for (final n in victims)
                FilledButton(
                  key: ValueKey('bandit-victim-$n'),
                  style: FilledButton.styleFrom(
                    backgroundColor: seatColors[n],
                    foregroundColor: const Color(0xff172025),
                  ),
                  onPressed: () => Navigator.pop(context, n),
                  child: Text(s.players[n].id),
                ),
            ],
          ),
        );
        if (chosen != null && mounted) {
          send(MoveBandit(best, victim: chosen));
        }
      }
    } else {
      if (move == _Move.inspect && s.phase == MatchPhase.actions) {
        // A direct tap on the middle of a road is unambiguous even when
        // the expanded hit areas of adjacent buildings overlap it.
        final roadTargets = <int>{
          ...MatchEngine.legalEdges(s),
          for (final road in s.roads.entries)
            if (road.value == s.active) road.key,
        };
        for (final id in roadTargets) {
          final edge = s.topology.edges[id];
          final a = g.vertex(s.topology.vertices[edge.a]);
          final b = g.vertex(s.topology.vertices[edge.b]);
          if ((tap - (a + b) / 2).distance <= (a - b).distance * .12) {
            if (s.roads[id] == s.active) {
              await _offerRoadExtension();
            } else {
              await _confirmRoad(id);
            }
            return;
          }
        }
        final reinforcement = _ownedTownOrCapitalAt(tap, g);
        if (reinforcement != null) {
          await _openBuildingOptions(reinforcement);
          return;
        }
        for (final entry in s.guards.entries) {
          if ((tap - g.vertex(s.topology.vertices[entry.key])).distance >
              math.max(22, g.radius * .35)) {
            continue;
          }
          final vertex = entry.key;
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => CompactAlertDialog(
              title: Text(
                '${entry.value.rank.name} Guard · strength ${entry.value.rank.strength}',
              ),
              content: ResourceLabel(
                '${entry.value.active ? 'Active' : 'Inactive'} · Upgrade cost: ${entry.value.rank == GuardRank.champion ? 'Maximum rank' : _costLabel(MatchEngine.promotionCost(entry.value.rank))}.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
                FilledButton(
                  key: ValueKey('guard-confirm-upgrade'),
                  onPressed: () {
                    if (MatchEngine.legalPromote(s, vertex)) {
                      Navigator.pop(dialogContext);
                      send(PromoteGuard(vertex));
                    } else {
                      _blockedAction(
                        'This guard cannot be promoted right now.',
                        from: dialogContext,
                      );
                    }
                  },
                  child: const Text('Upgrade Guard'),
                ),
                if (_canMoveGuard(vertex))
                  FilledButton.tonal(
                    key: const ValueKey('guard-confirm-move'),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      if (!_canMoveGuard(vertex)) return;
                      _updateView(() {
                        _clearActionSelection();
                        choice = _Move.guardMove;
                        selectedGuard = vertex;
                        _mobilePage = null;
                      });
                    },
                    child: const Text('Move Guard'),
                  ),
                if (MatchEngine.legalActivate(s, vertex))
                  TextButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      send(ActivateGuard(vertex));
                    },
                    child: ResourceLabel(
                      'Activate · ${_costLabel(MatchEngine.activateCost)}',
                    ),
                  ),
              ],
            ),
          );
          return;
        }
        final village = _ownedVillageAt(tap, g);
        if (village != null &&
            !MatchEngine.legalUpgrades(s).contains(village)) {
          return;
        }
        for (final vertex in {
          ?village,
          ...MatchEngine.legalVertices(s),
          ...MatchEngine.legalUpgrades(s),
          for (var v = 0; v < s.topology.vertices.length; v++)
            if (MatchEngine.legalRecruit(s, v)) v,
        }) {
          if (vertex != village &&
              (tap - g.vertex(s.topology.vertices[vertex])).distance >
                  math.min(18, g.radius * .3)) {
            continue;
          }
          if (!mounted) return;
          final upgrade = s.sites.containsKey(vertex);
          final canRecruit = MatchEngine.legalRecruit(s, vertex);
          final canVillage = MatchEngine.legalVillage(s, vertex);
          final event = await showDialog<MatchEvent>(
            context: context,
            builder: (context) => CompactAlertDialog(
              title: Text(
                upgrade ? 'Upgrade village?' : 'Build at this junction',
              ),
              backgroundColor: gameColor(
                context,
                const Color(0xff24211b),
                light: const Color(0xfffffaf2),
              ),
              scrollable: true,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 24,
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (upgrade) ...[
                      ResourceLabel(_upgradeCostLabel()),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () =>
                            Navigator.pop(context, UpgradeSite(vertex)),
                        child: const Text('Upgrade village'),
                      ),
                    ],
                    if (canVillage)
                      _junctionBuildChoice(
                        key: const ValueKey('build-village-at-junction'),
                        title: 'Build village',
                        icon: Icons.home_rounded,
                        cost: MatchEngine.villageCost,
                        primary: true,
                        onPressed: () =>
                            Navigator.pop(context, PlaceVillage(vertex)),
                      ),
                    if (canVillage && canRecruit) const SizedBox(height: 8),
                    if (canRecruit)
                      _junctionBuildChoice(
                        key: const ValueKey('build-guard-at-junction'),
                        title: 'Build Guard',
                        icon: Icons.shield_outlined,
                        cost:
                            s.players[viewerSeat].level(
                                  StrategyDeck.governance,
                                ) >=
                                4
                            ? {Resource.wool: 1}
                            : MatchEngine.recruitCost,
                        primary: !canVillage,
                        onPressed: () =>
                            Navigator.pop(context, RecruitGuard(vertex)),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  key: ValueKey('board-dialog-cancel'),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          );
          if (mounted && event != null) send(event);
          return;
        }
        final near = _roadNear(tap, g, [
          ...MatchEngine.legalEdges(s),
          for (final road in s.roads.entries)
            if (road.value == s.active) road.key,
        ]);
        if (near != null) {
          if (s.roads[near] == s.active) {
            await _offerRoadExtension();
          } else {
            await _confirmRoad(near);
          }
          return;
        }
      }
    }
  }

  Widget _junctionBuildChoice({
    required Key key,
    required String title,
    required IconData icon,
    required Map<Resource, int> cost,
    required bool primary,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final style = OutlinedButton.styleFrom(
      foregroundColor: scheme.onSurface,
      backgroundColor: primary
          ? scheme.primary.withValues(alpha: .055)
          : Colors.transparent,
      side: BorderSide(
        color: primary ? scheme.primary : scheme.outline.withValues(alpha: .7),
        width: primary ? 1.4 : 1,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      alignment: Alignment.centerLeft,
    );
    final content = Row(
      children: [
        Icon(icon, size: 24, color: scheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w400,
                  fontSize: 16,
                ),
              ),
              if (cost.isNotEmpty) const SizedBox(height: 5),
              Wrap(
                spacing: 10,
                runSpacing: 5,
                children: [
                  for (final entry in cost.entries)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ResourceIcon(entry.key, size: 16),
                        const SizedBox(width: 4),
                        Text(
                          '${entry.value}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: scheme.onSurfaceVariant,
                          ),
                          semanticsLabel:
                              '${entry.value} ${entry.key.displayName}',
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Icon(
          Icons.chevron_right,
          size: 20,
          color: primary ? scheme.primary : null,
        ),
      ],
    );
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: style,
      child: content,
    );
  }

  List<int> get availableTargets => switch (move) {
    _Move.village => MatchEngine.legalVertices(s),
    _Move.road => MatchEngine.legalEdges(s),
    _Move.upgrade => MatchEngine.legalUpgrades(s),
    _Move.fortify => [
      for (final v in s.sites.keys)
        if (MatchEngine.legalFort(s, v)) v,
    ],
    _Move.recruit => [
      for (var v = 0; v < s.topology.vertices.length; v++)
        if (MatchEngine.legalRecruit(s, v)) v,
    ],
    _Move.activate => [
      for (final v in s.guards.keys)
        if (MatchEngine.legalActivate(s, v)) v,
    ],
    _Move.promote => [
      for (final v in s.guards.keys)
        if (MatchEngine.legalPromote(s, v)) v,
    ],
    _Move.guardMove =>
      selectedGuard == null
          ? [
              for (final v in s.guards.keys)
                if (s.guards[v]!.owner == s.active &&
                    s.guards[v]!.active &&
                    s.guards[v]!.actedTurn != s.turnSerial &&
                    MatchEngine.legalGuardDestinations(s, v).isNotEmpty)
                  v,
            ]
          : MatchEngine.legalGuardDestinations(s, selectedGuard!),
    _Move.bandit => [
      for (var i = 0; i < s.board.tiles.length; i++)
        if (i != s.banditTile) i,
    ],
    _Move.inspect => <int>[],
  };
}
