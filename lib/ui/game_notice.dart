import 'package:material_ui/material_ui.dart';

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
