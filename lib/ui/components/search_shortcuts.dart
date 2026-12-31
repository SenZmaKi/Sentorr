import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/search_focus.dart';
import 'app_shell.dart';

/// Opens Search ready to type from anywhere in the shell: Ctrl+F or Ctrl+K
/// (Cmd on macOS), or a remote's search key.
class SearchShortcuts extends ConsumerWidget {
  const SearchShortcuts({super.key, this.enabled = true, required this.child});

  /// Off under a full player, which has its own keys.
  final bool enabled;

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    void open() {
      ref.read(appDestinationProvider.notifier).go(AppDestination.search);
      ref.read(searchFocusProvider.notifier).request();
    }

    return CallbackShortcuts(
      bindings: !enabled
          ? const {}
          : {
              for (final key in [
                LogicalKeyboardKey.keyF,
                LogicalKeyboardKey.keyK,
              ])
                SingleActivator(
                  key,
                  meta: mac,
                  control: !mac,
                  includeRepeats: false,
                ): open,
              const SingleActivator(
                LogicalKeyboardKey.browserSearch,
                includeRepeats: false,
              ): open,
            },
      child: child,
    );
  }
}
