import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../following/notifier.dart';
import '../../imdb/models.dart';
import '../../library/notifier.dart';
import '../../notifications/notification_service.dart';
import '../shared/title_route.dart';
import '../shared/player_view.dart';
import '../pages/downloads/downloads_tabs.dart';
import '../pages/settings/settings_page.dart';
import '../pages/settings/settings_category.dart';
import '../shared/window_manager.dart';

final _log = Logger('sentorr.notifications.taps');

/// Brings Sentorr forward on what a clicked notification is about.
class NotificationTaps extends ConsumerStatefulWidget {
  const NotificationTaps({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<NotificationTaps> createState() => _NotificationTapsState();
}

class _NotificationTapsState extends ConsumerState<NotificationTaps> {
  late final StreamSubscription<NotificationTarget> _taps;

  @override
  void initState() {
    super.initState();
    final notifications = ref.read(notificationServiceProvider);
    _taps = notifications.taps.listen(_open);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final target in notifications.takePendingTargets()) {
        _open(target);
      }
    });
  }

  void _open(NotificationTarget target) {
    unawaited(WindowManager.getInstance().focus());
    ref.read(playerViewProvider.notifier).uncover();
    switch (target) {
      case SeriesTarget():
        _openSeries(target);
      case UpdatesTarget():
        ref.openSettings(SettingsCategory.updates);
      case DownloadsTarget(:final place):
        ref.showDownloads(place);
    }
  }

  void _openSeries(SeriesTarget target) {
    final id = target.seriesId;
    final known =
        ref
            .read(followedSeriesProvider)
            .where((s) => s.id == id)
            .firstOrNull
            ?.series ??
        ref
            .read(libraryProvider)
            .where((e) => e.item.series?.id == id)
            .firstOrNull
            ?.item
            .series;
    // No longer followed: its page loads the rest from the id.
    final series =
        known ??
        switch (target.title) {
          final title? => ImdbTitle(
            id: id,
            title: title,
            canHaveEpisodes: true,
          ),
          null => null,
        };
    if (series == null) {
      _log.info('Notification for $id names a series no longer known');
      return;
    }
    ref.openTitle(
      series,
      season: target.season,
      episodeId: target.episodeId,
      section: target.season == null ? null : TitleSection.episodes,
    );
  }

  @override
  void dispose() {
    unawaited(_taps.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
