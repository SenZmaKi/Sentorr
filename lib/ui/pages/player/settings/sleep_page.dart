import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/sleep_timer.dart';
import '../menu_rows.dart';

class SleepPage extends ConsumerWidget {
  const SleepPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerMenuRow(
          label: 'Off',
          selected: timer == null,
          onTap: notifier.cancel,
        ),
        for (final minutes in const [15, 30, 45, 60, 90])
          PlayerMenuRow(
            label: '$minutes minutes',
            selected: timer?.duration == Duration(minutes: minutes),
            onTap: () => notifier.set(Duration(minutes: minutes)),
          ),
        PlayerMenuRow(
          label: 'End of video',
          selected: timer?.endOfItem == true,
          onTap: notifier.endOfItem,
        ),
      ],
    );
  }
}
