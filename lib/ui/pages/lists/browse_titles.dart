import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../components/app_shell.dart';
import '../../components/buttons.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// Under the note on an empty list, somewhere for a TV remote to go.
class BrowseTitles extends ConsumerWidget {
  const BrowseTitles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (context.input != InputMode.remote) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s16),
      child: SButton(
        label: 'Find something to watch',
        icon: Icons.search_rounded,
        onPressed: () =>
            ref.read(appDestinationProvider.notifier).go(AppDestination.search),
      ),
    );
  }
}
