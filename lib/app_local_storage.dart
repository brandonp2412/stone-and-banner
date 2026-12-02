part of 'main.dart';

extension _AppLocalStorage on _StoneBannerAppState {
  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        _updateView(() {
          themeMode = ThemeMode.values.firstWhere(
            (m) => m.name == prefs.getString("themeMode"),
            orElse: () => ThemeMode.dark,
          );
          pauseInBackground = prefs.getBool("pauseInBackground") ?? true;
          autoSkipBots = prefs.getBool('autoSkipBots') ?? false;
          aiDelaySeconds = prefs.getDouble("aiDelaySeconds") ?? 2.4;
          ai.delay = Duration(milliseconds: (aiDelaySeconds * 1000).round());
        });
      }
      if (mounted && !_setupEdited) {
        try {
          final raw = prefs.getString(_StoneBannerAppState._setupKey);
          if (raw != null) {
            final data = jsonDecode(raw) as Map<String, dynamic>;
            _restoringSetup = true;
            _updateView(() {
              if (data['seats'] is int &&
                  data['seats'] >= 3 &&
                  data['seats'] <= 6) {
                seats = data['seats'] as int;
              }
              if (data['computerOpponents'] is bool) {
                computerOpponents = data['computerOpponents'] as bool;
              }
              botDifficulty = BotDifficulty.parse(data['botDifficulty']);
              final count = data['aiOpponentCount'];
              if (count is int && count > 0 && count < seats) {
                aiOpponentCount = count;
              }
              final storedNames = data['names'];
              if (storedNames is List) {
                for (
                  var i = 0;
                  i < names.length && i < storedNames.length;
                  i++
                ) {
                  if (storedNames[i] is String) names[i].text = storedNames[i];
                }
              }
            });
          }
        } on Object {
          // Invalid setup preferences must not prevent match recovery.
        } finally {
          _restoringSetup = false;
        }
      }
      var replay = prefs.getString(_StoneBannerAppState._savedMatchKey);
      DateTime? restoredStartedAt;
      DateTime? restoredFinishedAt;
      var restoredAiSeats = <int>{};
      var restoredDifficulty = BotDifficulty.hard;
      final session = prefs.getString(_StoneBannerAppState._savedSessionKey);
      if (session != null) {
        try {
          final data = jsonDecode(session) as Map<String, dynamic>;
          final encoded = data['replay'];
          final ids = data['computerSeats'];
          if (data['version'] == 2 &&
              encoded is String &&
              ids is List &&
              ids.every((id) => id is int && id >= 0)) {
            replay = encoded;
            restoredDifficulty = BotDifficulty.parse(data['botDifficulty']);
            restoredAiSeats = ids.cast<int>().toSet();
            final startedAt = data['startedAt'];
            final finishedAt = data['finishedAt'];
            restoredStartedAt = startedAt is String
                ? DateTime.tryParse(startedAt)
                : null;
            restoredFinishedAt = finishedAt is String
                ? DateTime.tryParse(finishedAt)
                : null;
          }
        } on Object {
          // Legacy replay remains available if this metadata was damaged.
        }
      }
      if (mounted && match == null) {
        _updateView(() {
          savedReplay = replay;
          _matchStartedAt = restoredStartedAt;
          _matchFinishedAt = restoredFinishedAt;
          savedAiSeats = restoredAiSeats;
          savedBotDifficulty = restoredDifficulty;
        });
        // Do not interrupt navigation if storage finishes loading late.
        if (replay != null &&
            page == Page.home &&
            !_friends.roomActive &&
            !_receivedAndroidInvite &&
            !P2pTransport.isHistoryNavigation &&
            P2pTransport.initialLink() == null &&
            P2pTransport.recoverableGuest() == null) {
          resume(automatic: true);
        }
      }
    } on Object {
      if (mounted) fail('Could not load the saved local match.');
    }
  }

  void _updateSetup(VoidCallback update) {
    _updateView(update);
    _saveSetup();
  }

  void _saveSetup() {
    if (_restoringSetup) return;
    _setupEdited = true;
    final encoded = jsonEncode({
      'names': [for (final name in names) name.text],
      'seats': seats,
      'computerOpponents': computerOpponents,
      'aiOpponentCount': aiOpponentCount,
      'botDifficulty': botDifficulty.name,
    });
    _saveTail = _saveTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(_StoneBannerAppState._setupKey, encoded)) {
          throw StateError('Storage rejected settings.');
        }
      } on Object {
        if (mounted) fail('Could not save game settings.');
      }
    });
  }

  void _save(MatchState state, {MatchState? previous, bool batch = false}) {
    if (kDebugMode && previous != null) {
      _debugEventsToSave.add((previous, state));
    }
    // Fast-forward can commit several moves between display frames.
    // Checkpoint a burst once, then save immediately when control returns.
    if (batch && state.phase != MatchPhase.finished) {
      _fastForwardCheckpoint = state;
      _fastForwardSaveTimer ??= Timer(
        const Duration(milliseconds: 150),
        _flushFastForwardSave,
      );
      return;
    }
    _fastForwardSaveTimer?.cancel();
    _fastForwardSaveTimer = null;
    _fastForwardCheckpoint = null;
    _writeSave(state);
  }

  void _writeSave(MatchState state) {
    _matchFinishedAt = state.phase == MatchPhase.finished
        ? _matchFinishedAt ?? DateTime.now().toUtc()
        : null;
    final duration = _elapsedMatchDuration();
    final debugEvents = _debugEventsToSave.toList();
    _debugEventsToSave.clear();
    final replay = MatchEngine.exportReplay(state);
    savedReplay = replay;
    savedAiSeats = {...aiSeats};
    savedBotDifficulty = matchBotDifficulty;
    final archivedComputerSeats = {...aiSeats};
    final archivedBotDifficulty = matchBotDifficulty;
    final session = jsonEncode({
      'version': 2,
      if (_matchStartedAt case final startedAt?)
        'startedAt': startedAt.toIso8601String(),
      if (_matchFinishedAt case final finishedAt?)
        'finishedAt': finishedAt.toIso8601String(),
      'replay': replay,
      'computerSeats': (aiSeats.toList()..sort()),
      'botDifficulty': matchBotDifficulty.name,
    });
    // Serialize writes: a slower prior event must never replace a newer replay.
    _saveTail = _saveTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(
              _StoneBannerAppState._savedSessionKey,
              session,
            ) ||
            !await prefs.setString(
              _StoneBannerAppState._savedMatchKey,
              replay,
            )) {
          throw StateError('Storage rejected the replay.');
        }
        for (final (before, after) in debugEvents) {
          await DebugMatchLog.append(prefs, before, after);
        }
        if (state.phase == MatchPhase.finished) {
          await MatchArchive.save(
            prefs,
            state,
            replay: replay,
            duration: duration,
            computerSeats: archivedComputerSeats,
            botDifficulty: archivedComputerSeats.isEmpty
                ? null
                : archivedBotDifficulty,
          );
        }
      } on Object {
        if (mounted) {
          fail('Autosave failed. Copy the replay to preserve this match.');
        }
      }
    });
  }

  Duration? _elapsedMatchDuration() {
    final startedAt = _matchStartedAt;
    if (startedAt == null) return null;
    final duration = (_matchFinishedAt ?? DateTime.now().toUtc()).difference(
      startedAt,
    );
    return duration.isNegative ? null : duration;
  }

  // Preserve replaced matches before their autosaves are overwritten.
  void _archiveReplacedMatch() {
    final duration = _elapsedMatchDuration();
    final prior = match;
    final replay = savedReplay;
    final archivedComputerSeats = {...(prior == null ? savedAiSeats : aiSeats)};
    final archivedBotDifficulty = prior == null
        ? savedBotDifficulty
        : matchBotDifficulty;
    if (prior == null && replay == null) return;
    _saveTail = _saveTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (prior != null) {
          await MatchArchive.save(
            prefs,
            prior,
            duration: duration,
            computerSeats: archivedComputerSeats,
            botDifficulty: archivedComputerSeats.isEmpty
                ? null
                : archivedBotDifficulty,
          );
        } else if (replay != null) {
          await MatchArchive.save(
            prefs,
            MatchEngine.importReplay(replay),
            replay: replay,
            duration: duration,
            computerSeats: archivedComputerSeats,
            botDifficulty: archivedComputerSeats.isEmpty
                ? null
                : archivedBotDifficulty,
          );
        }
      } on Object {
        if (mounted) fail('Could not archive the previous match.');
      }
    });
  }

  Future<void> _showMatchHistory(BuildContext context) async {
    await _saveTail;
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MatchHistoryPage(prefs: prefs)),
    );
  }
}
