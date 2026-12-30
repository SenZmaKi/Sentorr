import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../downloads/manager.dart';
import '../titles/episodes.dart';
import 'download_review.dart';
import 'group_offline.dart';
import 'notifier.dart';
import 'season_download.dart';

final seasonOfflineProvider = Provider.family<GroupOffline, SeasonKey>((
  ref,
  key,
) {
  final (seriesId, season) = key;
  final entries = ref.watch(
    libraryProvider.select(
      (all) => [
        for (final e in all)
          if (e.item.series?.id == seriesId && e.item.season == season) e,
      ],
    ),
  );
  final copying = ref.watch(
    copyingProvider.select(
      (all) => [
        for (final c in all.values)
          if (c.entry.item.series?.id == seriesId &&
              c.entry.item.season == season)
            c,
      ],
    ),
  );
  return GroupOffline.of(
    entries: entries,
    copying: copying,
    all: ref.watch(downloadsProvider).value ?? const [],
    finding: ref.watch(
      downloadReviewsProvider.select(
        (all) => all.any((r) => r.series?.id == seriesId && r.season == season),
      ),
    ),
    queueing: ref.watch(seasonDownloadsProvider.select((s) => s.contains(key))),
  );
});
