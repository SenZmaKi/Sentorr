import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../following/auto_downloads.dart';
import '../../following/notifier.dart';
import '../../following/setup.dart';
import '../../imdb/models.dart';
import '../../lists/models.dart';
import '../../lists/notifier.dart';
import '../../settings/models.dart';
import '../../settings/notifier.dart';
import '../shared/title_icons.dart';
import 'buttons.dart';
import 'confirm_dialog.dart';
import 'menu.dart';

/// Puts [title] on one of the viewer's lists, or moves or takes it off.
/// Labelled with the list it is on. A series being watched also turns its
/// new-episode notifications and downloads on or off here.
class ListButton extends ConsumerWidget {
  const ListButton({super.key, required this.title, this.compact = false});

  final ImdbTitle title;

  /// Icon-only action for preview cards.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(watchStatusProvider(title.id));
    final lists = ref.read(watchListsProvider.notifier);
    return ActionMenu(
      title: title.title,
      actions: [
        for (final s in WatchStatus.values)
          MenuAction(
            s.label,
            icon: statusIcon(s),
            checked: s == status,
            stayOpen: false,
            onPressed: () => lists.set(title, s),
          ),
        if (status == WatchStatus.watching || status == WatchStatus.rewatching)
          ..._episodeActions(ref),
        if (status != null)
          MenuAction(
            'Remove from lists',
            icon: Icons.close_rounded,
            destructive: true,
            onPressed: () => removeFromLists(context, ref, title),
          ),
      ],
      builder: (context, menu) => compact
          ? SIconButton(
              icon: status == null
                  ? Icons.bookmark_add_outlined
                  : statusIcon(status),
              tooltip: status?.label ?? 'Add to list',
              selected: status != null,
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            )
          : SButton(
              label: status?.label ?? 'Add to list',
              icon: status == null
                  ? Icons.bookmark_add_outlined
                  : statusIcon(status),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            ),
    );
  }

  List<MenuAction> _episodeActions(WidgetRef ref) {
    final followed = ref.watch(followedProvider(title.id));
    // Asked for again here, should it have failed when the list changed.
    final setup = ref.watch(followSetupProvider(title.id));
    if (followed == null && setup.hasError) {
      return [
        MenuAction(
          'Retry new episode options',
          icon: Icons.refresh_rounded,
          stayOpen: true,
          onPressed: () => ref.invalidate(followSetupProvider(title.id)),
        ),
      ];
    }
    if (followed == null) return const [];
    final mode = ref.watch(
      settingsProvider.select((s) => s.following.autoDownload),
    );
    final alerts = ref.watch(
      settingsProvider.select((s) => s.notifications.notifyNewEpisodes),
    );
    final notifier = ref.read(followedSeriesProvider.notifier);
    final auto = ref.read(autoDownloadsProvider);
    final downloads = auto.enabledFor(followed);
    return [
      MenuAction(
        alerts
            ? 'Notify about new episodes'
            : 'Notify about new episodes (off in settings)',
        checked: followed.notify,
        onPressed: () => notifier.setNotify(title.id, !followed.notify),
      ),
      if (mode != AutoDownload.off)
        MenuAction(
          'Download new episodes on this device',
          checked: downloads,
          onPressed: () async {
            await notifier.setAutoDownload(title.id, !downloads);
            if (!downloads) unawaited(auto.check(title.id));
          },
        ),
      if (mode != AutoDownload.off && followed.autoDownload != null)
        MenuAction(
          'Use the default for downloads',
          icon: Icons.settings_backup_restore_rounded,
          stayOpen: true,
          onPressed: () => notifier.setAutoDownload(title.id, null),
        ),
    ];
  }
}

/// Takes [title] off the viewer's lists once confirmed, even when what
/// asked is gone by then.
Future<void> removeFromLists(
  BuildContext context,
  WidgetRef ref,
  ImdbTitle title,
) async {
  final lists = ref.read(watchListsProvider.notifier);
  final ok = await confirm(
    context,
    title: 'Remove ${title.title} from your lists?',
    message: 'Any new-episode notifications and downloads set for it stop too.',
    confirmLabel: 'Remove',
  );
  if (ok) await lists.set(title, null);
}
