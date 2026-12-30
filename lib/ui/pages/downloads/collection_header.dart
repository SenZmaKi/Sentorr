import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/offline.dart';
import '../../../imdb/models.dart';
import '../../components/title_link.dart';
import '../../shared/collection_download_actions.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';
import 'group_header.dart';

/// Heads a collection's movies while any is on its way, counting those
/// already finished.
class CollectionHeader extends ConsumerWidget {
  const CollectionHeader({
    super.key,
    required this.id,
    required this.name,
    required this.first,
    required this.movies,
  });

  final int id;
  final String name;

  /// The movie whose page the heading opens, at the whole collection.
  final ImdbTitle first;

  /// IMDb ids of the collection's movies on this device or on their way.
  final Set<String> movies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(moviesOfflineProvider(moviesKey(movies)));
    return GroupHeader(
      title: TitleLink(
        title: first,
        section: TitleSection.collection,
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.type.label.copyWith(color: context.colors.foreground),
        ),
      ),
      group: group,
      noun: 'collection',
      item: 'movie',
      onPause: (pause) => ref.pauseCollection(id, group.downloadIds, pause),
      onCancel: () => ref.cancelCollection(context, name, movies),
    );
  }
}
