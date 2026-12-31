import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../search/models.dart';
import '../../../search/notifier.dart';
import '../../components/app_shell.dart';
import '../../components/hero_frame.dart';
import '../../components/inline_link.dart';
import '../../shared/theme/theme.dart';

/// Whether Search can be narrowed to [genre].
bool canBrowse(String genre) => imdbGenres.contains(genre);

void browseGenre(WidgetRef ref, String genre) {
  ref.read(searchProvider.notifier).update((_) => SearchQuery(genres: {genre}));
  ref.read(appDestinationProvider.notifier).go(AppDestination.search);
}

/// A genre chip that browses the genre in Search; plain when Search has no
/// such filter.
class GenreLink extends ConsumerWidget {
  const GenreLink(this.genre, {super.key});

  final String genre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canBrowse(genre)) return OverlayGenreChip(genre);
    return InlineLink(
      semanticLabel: 'Browse $genre',
      focusColor: OverlayColors.focus,
      onTap: () => browseGenre(ref, genre),
      child: OverlayGenreChip(genre),
    );
  }
}
