import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';

typedef StreamingEdit = void Function(
  StreamingSettings Function(StreamingSettings) change,
);

/// Hands a group the streaming settings and a way to change them.
class StreamingScope extends ConsumerWidget {
  const StreamingScope(this.builder, {super.key});

  final Widget Function(StreamingSettings settings, StreamingEdit edit) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => builder(
    ref.watch(settingsProvider.select((s) => s.streaming)),
    (change) => ref
        .read(settingsProvider.notifier)
        .update((a) => a.copyWith(streaming: change(a.streaming))),
  );
}
