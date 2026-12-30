import 'package:material_ui/material_ui.dart';

class GameNotice {
  const GameNotice._();

  /// [action] sits at the end of the notice, such as a Join button that
  /// tests can find by its semantics identifier.
  static SnackBar snackBar(
    BuildContext context,
    String message, {
    Widget? action,
    Duration duration = const Duration(seconds: 4),
  }) => SnackBar(
    content: action == null
        ? Text(message)
        : Row(
            children: [
              Expanded(child: Text(message)),
              TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context)
                        .colorScheme
                        .inversePrimary,
                  ),
                ),
                child: action,
              ),
            ],
          ),
    behavior: SnackBarBehavior.floating,
    width: MediaQuery.sizeOf(context).width > 460 ? 420 : null,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    duration: duration,
    persist: false,
  );
}
