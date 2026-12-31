import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/stream/subtitle_store.dart';
import 'menu_rows.dart';
import 'local_actions.dart';

/// Adds a subtitle file from this device to the tracks.
class LoadSubtitleRow extends ConsumerWidget {
  const LoadSubtitleRow({super.key, required this.actions});

  final LocalPlayerActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlayerMenuRow(
    icon: Icons.file_open_outlined,
    label: 'Load subtitle file…',
    onTap: () =>
        unawaited(actions.loadSubtitles(ref.read(subtitleStoreProvider))),
  );
}
