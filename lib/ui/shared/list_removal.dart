import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../imdb/models.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../library/pending_downloads.dart';
import '../../lists/notifier.dart';
import '../../player/models.dart';
import '../components/confirm_dialog.dart';
import '../components/toggle.dart';
import 'download_removal.dart';
import 'theme/theme.dart';

/// Takes [title] off the viewer's lists once confirmed, and stops its
/// unfinished downloads if they ask for that as well.
Future<void> removeFromLists(BuildContext context, ImdbTitle title) async {
  // Outlives the menu or preview this was asked from.
  final container = ProviderScope.containerOf(context, listen: false);
  bool ofTitle(PlaybackItem i) =>
      i.title.id == title.id || i.series?.id == title.id;
  final asked = _unfinished(container, ofTitle);
  final n = asked.length;
  final cancel = ValueNotifier(false);
  final series = title.canHaveEpisodes == true;
  final ok = await confirm(
    context,
    title: 'Remove ${title.title} from your lists?',
    message: [
      if (series) 'New episodes are no longer announced or downloaded.',
      'Finished downloads stay, and so does what you have watched.',
    ].join(' '),
    confirmLabel: 'Remove',
    extra: n == 0
        ? null
        : _CancelToo(
            label: n == 1
                ? 'Also cancel its unfinished download'
                : 'Also cancel its $n unfinished downloads',
            value: cancel,
          ),
  );
  if (!ok) return;
  await container.read(watchListsProvider.notifier).set(title, null);
  if (!cancel.value) return;
  await reported("Couldn't cancel the downloads of ${title.title}", () async {
    for (final p in container.read(pendingDownloadsProvider).values.toList()) {
      if (asked.contains(p.item.id)) p.cancel();
    }
    // Any that finished while the viewer was asked stay.
    await cancelGroup(container, (e) => asked.contains(e.id));
  });
}

/// The ids of [wanted] items being prepared, queued, downloaded or copied.
Set<String> _unfinished(
  ProviderContainer container,
  bool Function(PlaybackItem) wanted,
) {
  final library = container.read(libraryProvider.notifier);
  return {
    for (final p in container.read(pendingDownloadsProvider).values)
      if (wanted(p.item)) p.item.id,
    for (final c in container.read(copyingProvider).values)
      if (wanted(c.entry.item)) c.entry.id,
    for (final e in container.read(libraryProvider))
      if (wanted(e.item) && library.stateOf(e) is Downloading) e.id,
  };
}

class _CancelToo extends StatelessWidget {
  const _CancelToo({required this.label, required this.value});
  final String label;
  final ValueNotifier<bool> value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: context.type.label.copyWith(color: context.colors.foreground),
        ),
      ),
      const SizedBox(width: Space.s16),
      ValueListenableBuilder(
        valueListenable: value,
        builder: (context, on, _) => SToggle(
          value: on,
          semanticLabel: label,
          onChanged: (v) => value.value = v,
        ),
      ),
    ],
  );
}
