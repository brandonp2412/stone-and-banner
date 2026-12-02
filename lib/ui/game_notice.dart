import 'dart:async';

import 'package:flutter/material.dart';

class GameNotice {
  const GameNotice._();

  static SnackBar snackBar(BuildContext context, String message) => SnackBar(
    content: Text(message),
    behavior: SnackBarBehavior.floating,
    width: MediaQuery.sizeOf(context).width > 460 ? 420 : null,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    duration: const Duration(seconds: 4),
    persist: false,
  );
}

class BlockedActionNotice {
  String? _lastMessage;
  DateTime? _lastTap;
  OverlayEntry? _entry;
  Timer? _timer;

  void showOnRepeat(BuildContext context, String message) {
    final now = DateTime.now();
    final repeated =
        _lastMessage == message &&
        now.difference(_lastTap!) < const Duration(seconds: 3);
    _lastMessage = message;
    _lastTap = now;
    if (!repeated) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _dismiss();
    final theme = Theme.of(context);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    _entry = OverlayEntry(
      builder: (_) => Positioned(
        bottom: bottom + 72,
        left: 16,
        right: 16,
        child: IgnorePointer(
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: theme.colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onInverseSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
    _timer = Timer(const Duration(seconds: 3), _dismiss);
  }

  void _dismiss() {
    _timer?.cancel();
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  void clear() {
    _lastMessage = null;
    _lastTap = null;
    _dismiss();
  }
}
