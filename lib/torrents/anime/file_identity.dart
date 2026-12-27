import 'package:anitomy_dart/anitomy_dart.dart';
import 'package:path/path.dart' as p;

import 'profiles.dart';

bool isProfiledAnimeEpisode(String? seriesId, int? season) =>
    season != null && season > 0 && animeProfiles.containsKey(seriesId);

/// Mixed anime bundles often contain movies numbered from 1 too. They must
/// never compete with the regular episode merely because their file is larger.
bool isAnimeExtra(String path) {
  final parts = p.split(path);
  for (var index = 0; index < parts.length; index++) {
    final part = index == parts.length - 1
        ? p.basenameWithoutExtension(parts[index])
        : parts[index];
    if (RegExp(
      r'^(movies?|specials?|ovas?|extras?|openings?|endings?)$',
      caseSensitive: false,
    ).hasMatch(part)) {
      return true;
    }
    final parser = Anitomy()..options.parseEpisodeTitle = false;
    parser.parse(part);
    if (parser.elements
        .getAll(ElementCategory.animeType)
        .any((type) => type.toLowerCase() != 'tv')) {
      return true;
    }
  }
  return false;
}
