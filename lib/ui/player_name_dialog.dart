import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/friends.dart';
import 'game_notice.dart';

/// Edit the persistent multiplayer name used for lobbies and invitations.
Future<void> showPlayerNameDialog(
  BuildContext context,
  FriendsController friends,
) async {
  var current = friends.displayName;
  if (current == null) {
    try {
      current = (await SharedPreferences.getInstance()).getString(
        playerNameKey,
      );
    } on Object {
      current = null;
    }
  }
  if (!context.mounted) return;
  final controller = TextEditingController(text: current ?? '');
  final name = await showDialog<String>(
    context: context,
    builder: (context) {
      void submit() => Navigator.pop(context, controller.text.trim());
      return AlertDialog(
        title: const Text('Your name'),
        content: Semantics(
          identifier: 'player-name-field',
          child: TextField(
            key: const ValueKey('player-name-field'),
            controller: controller,
            autofocus: true,
            maxLength: playerNameMaxLength,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              helperText: 'Used in every lobby and on friend invitations',
            ),
            onSubmitted: (_) => submit(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          Semantics(
            identifier: 'player-name-save',
            child: FilledButton(
              key: const ValueKey('player-name-save'),
              onPressed: submit,
              child: const Text('Save'),
            ),
          ),
        ],
      );
    },
  );
  controller.dispose();
  if (name == null || name.isEmpty) return;
  try {
    await friends.setDisplayName(name);
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(GameNotice.snackBar(context, '$error'));
    }
  }
}
