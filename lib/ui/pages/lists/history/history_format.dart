import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../../../shared/title_format.dart';

/// "Today", "Dec 12", "Week of Dec 7, 2026" or "Dec 2026".
String spanLabel(HistorySpan span) => switch (span.unit) {
  HistoryUnit.day => relativeDay(span.start),
  HistoryUnit.week => 'Week of ${dateLabel(span.start)}',
  HistoryUnit.month => '${shortMonth(span.start.month)} ${span.start.year}',
};

String _count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

/// "2 movies, 5 episodes".
String tallyLabel(Iterable<WatchEntry> entries) {
  final episodes = entries.where((e) => e.isEpisode).length;
  final movies = entries.length - episodes;
  return [
    if (movies > 0) _count(movies, 'movie'),
    if (episodes > 0) _count(episodes, 'episode'),
  ].join(', ');
}

/// The titles among [entries], each named once.
String namesLabel(Iterable<WatchEntry> entries) =>
    {for (final e in entries) e.show.title}.join(', ');

/// "S2 E3–E7", or "S1 E9, S2 E1–E2" across seasons; episodes skipped between
/// them are not claimed.
String episodesLabel(List<WatchEntry> entries) {
  final bySeason = <int?, List<int>>{};
  for (final e in entries) {
    final numbers = bySeason[e.season] ??= [];
    if (e.episode case final n?) numbers.add(n);
  }
  final seasons = bySeason.keys.toList()
    ..sort((a, b) => (a ?? -1).compareTo(b ?? -1));
  return [
    for (final season in seasons)
      [
        episodeCode(season, null),
        _ranges(bySeason[season]!.toSet().toList()..sort()),
      ].where((part) => part.isNotEmpty).join(' '),
  ].join(', ');
}

String _ranges(List<int> numbers) {
  final parts = <String>[];
  for (var i = 0; i < numbers.length; i++) {
    final from = numbers[i];
    while (i + 1 < numbers.length && numbers[i + 1] == numbers[i] + 1) {
      i++;
    }
    parts.add(from == numbers[i] ? 'E$from' : 'E$from–E${numbers[i]}');
  }
  return parts.join(', ');
}
