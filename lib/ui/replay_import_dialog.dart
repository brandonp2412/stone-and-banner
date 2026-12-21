import 'package:material_ui/material_ui.dart';

import 'compact_layout.dart';

/// Owns the controller until the dialog's exit animation has finished.
class ReplayImportDialog extends StatefulWidget {
  const ReplayImportDialog({super.key});

  @override
  State<ReplayImportDialog> createState() => _ReplayImportDialogState();
}

class _ReplayImportDialogState extends State<ReplayImportDialog> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CompactAlertDialog(
    title: const Row(
      children: [
        Icon(Icons.file_download_outlined),
        SizedBox(width: 10),
        Expanded(child: Text('Import replay')),
      ],
    ),
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    content: TextField(
      key: ValueKey('replay-input'),
      controller: controller,
      minLines: 1,
      maxLines: 3,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      decoration: const InputDecoration(
        labelText: 'Paste replay JSON',
        helperText: 'Compact share codes also work',
        border: OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        key: ValueKey('replay-cancel'),
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      Semantics(
        identifier: 'replay-load',
        child: FilledButton(
          key: ValueKey('replay-load'),
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('Load'),
        ),
      ),
    ],
  );
}
