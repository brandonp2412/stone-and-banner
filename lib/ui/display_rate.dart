import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps an adaptive Android display at its peak refresh rate.
///
/// A still board lets the panel idle, at 24 Hz on a Galaxy S25. Left alone it
/// takes about 270 ms to notice an animation, which is the fastest part of a
/// dice throw. Asking for the peak rate switches it at once. Hold it only while
/// something moves, because a fast panel costs battery.
abstract final class DisplayRate {
  static const channel = MethodChannel('stone_and_banner/display');
  static final _holders = <Object>{};

  /// Off reproduces the original stutter, for `tool/profile_dice_roll.dart`.
  @visibleForTesting
  static bool enabled = true;

  /// Each [holder] releases only its own hold, so a board that is replaced
  /// cannot cancel the hold of the board that replaced it.
  static void setHeld(Object holder, bool held) {
    final before = _holders.isNotEmpty;
    if (held && enabled) {
      _holders.add(holder);
    } else {
      _holders.remove(holder);
    }
    if (before == _holders.isNotEmpty) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    unawaited(_send(_holders.isNotEmpty));
  }

  static Future<void> _send(bool held) async {
    try {
      await channel.invokeMethod<void>('holdPeakRate', held);
    } on MissingPluginException {
      // Widget tests have no native bridge.
    } on PlatformException {
      // The system may refuse. The match plays on at the default rate.
    }
  }
}
