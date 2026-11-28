import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key, this.invitation, this.suggested = const []});
  final String? invitation;
  final List<String> suggested;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  static const _key = 'multiplayer_friends_v1';
  final _name = TextEditingController();
  List<String> _friends = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _friends = prefs.getStringList(_key) ?? [];
      _loading = false;
    });
  }

  Future<void> _change(String name, {bool remove = false}) async {
    name = name.trim();
    if (name.isEmpty || _loading) return;
    final next = [..._friends]
      ..removeWhere((friend) => friend.toLowerCase() == name.toLowerCase());
    if (!remove) next.add(name);
    next.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(_key, next) || !mounted) return;
    setState(() => _friends = next);
    _name.clear();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Friends')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Saved on this device. Send friends your room link using your usual messaging app.',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    maxLength: 32,
                    decoration: const InputDecoration(
                      labelText: 'Friend name',
                      counterText: '',
                    ),
                    onSubmitted: (value) => _change(value),
                  ),
                ),
                IconButton(
                  tooltip: 'Add friend',
                  onPressed: _loading ? null : () => _change(_name.text),
                  icon: const Icon(Icons.person_add_alt_1),
                ),
              ],
            ),
            for (final name in widget.suggested.where(
              (name) =>
                  !_friends.any((f) => f.toLowerCase() == name.toLowerCase()),
            ))
              ListTile(
                title: Text(name),
                subtitle: const Text('In this room'),
                trailing: IconButton(
                  tooltip: 'Add $name',
                  onPressed: _loading ? null : () => _change(name),
                  icon: const Icon(Icons.person_add_alt_1),
                ),
              ),
            if (!_loading && _friends.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('No saved friends yet.'),
              ),
            for (final friend in _friends)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(friend),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.invitation != null)
                      IconButton(
                        tooltip: 'Copy invitation for $friend',
                        icon: const Icon(Icons.link),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: widget.invitation!),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Invitation copied for $friend'),
                              ),
                            );
                          }
                        },
                      ),
                    IconButton(
                      tooltip: 'Remove $friend',
                      icon: const Icon(Icons.person_remove_outlined),
                      onPressed: () => _change(friend, remove: true),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
