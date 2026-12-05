import '../imdb/images.dart';
import '../player/models.dart';

/// What Discord shows while [item] plays, e.g. "Watching Severance" over
/// "S1E2 · Half Loop" with the poster and a progress bar. [startedAt] is
/// when playback would have begun had it never paused or seeked; it is
/// null while paused, which hides the bar and leaves Discord's own timer
/// of how long the status has been up.
Map<String, Object?> discordActivity(
  PlaybackItem item, {
  DateTime? startedAt,
  Duration duration = Duration.zero,
}) {
  final show = item.series ?? item.title;
  final detail = item.isEpisode
      ? 'S${item.season}E${item.episode} · ${item.name}'
      : item.title.releaseYear?.toString();
  final state = startedAt != null
      ? detail
      : [
          if (item.isEpisode) 'S${item.season}E${item.episode}',
          'Paused',
        ].join(' · ');
  return {
    // Watching, with the details line as the name in member lists.
    'type': 3,
    'status_display_type': 2,
    'details': _text(show.title),
    if (state != null) 'state': _text(state),
    'assets': {
      if (item.artwork case final art?)
        'large_image': imdbImageUrl(art.url, width: 360),
      'large_text': _text(item.label),
    },
    if (startedAt != null && duration > Duration.zero)
      'timestamps': {
        'start': startedAt.millisecondsSinceEpoch,
        'end': startedAt.add(duration).millisecondsSinceEpoch,
      },
    'buttons': [
      {
        'label': 'View on IMDb',
        'url': 'https://www.imdb.com/title/${show.id}/',
      },
      {'label': 'Get Sentorr', 'url': 'https://senzmaki.github.io/Sentorr/'},
    ],
  };
}

/// Discord takes 2 to 128 characters per line.
String _text(String s) {
  final t = s.trim();
  if (t.length > 128) return '${t.substring(0, 127)}…';
  return t.length < 2 ? t.padRight(2, '​') : t;
}
