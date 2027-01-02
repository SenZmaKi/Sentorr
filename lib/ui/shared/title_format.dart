import '../../imdb/models.dart';
import '../../torrents/models.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Sep" for 9.
String shortMonth(int month) => _months[month - 1];

String kindLabel(ImdbTitle t) => switch (t.typeId) {
  'movie' => 'Movie',
  'tvSeries' => 'Series',
  'tvMiniSeries' => 'Limited series',
  _ => t.type ?? 'Title',
};

String? yearLabel(ImdbTitle t) {
  final start = t.releaseYear;
  if (start == null) return null;
  if (t.canHaveEpisodes != true) return '$start';
  final end = t.endYear;
  // A null end year is not proof a series is ongoing; show the start only.
  return end == null || end == start ? '$start' : '$start–$end';
}

String durationLabel(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h == 0 ? '$m min' : (m == 0 ? '$h h' : '$h h $m min');
}

String episodeCode(int? season, int? episode) =>
    ['S${season ?? '?'}', if (episode != null) 'E$episode'].join(' ');

/// "Season 2", or "Specials" for the season IMDb numbers 0.
String seasonLabel(int season) => season == 0 ? 'Specials' : 'Season $season';

/// "Mar 4, 2027", or as much of [date] as is known; null without a year.
String? partialDateLabel(ImdbDate? date) => switch (date) {
  ImdbDate(:final dateTime?) => dateLabel(dateTime),
  ImdbDate(:final year?, :final month?) => '${_months[month - 1]} $year',
  ImdbDate(:final year?) => '$year',
  _ => null,
};

/// "Today", "Yesterday", weekday within a week, else "Sep 17"; "Tomorrow"
/// and then the date for days to come.
String relativeDay(DateTime date) {
  final now = DateTime.now();
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(date.year, date.month, date.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days == -1) return 'Tomorrow';
  if (days > 0 && days < 7) {
    return const [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ][date.weekday - 1];
  }
  final month = _months[date.month - 1];
  return date.year == now.year
      ? '$month ${date.day}'
      : '$month ${date.day}, ${date.year}';
}

/// When something last happened, mid-sentence: "just now", "5 minutes ago",
/// "3 hours ago", then "yesterday", "on Monday" or "on Sep 17".
String agoLabel(DateTime date) {
  final now = DateTime.now();
  final since = now.difference(date);
  if (since.inMinutes < 1) return 'just now';
  String count(int n, String unit) => '$n $unit${n == 1 ? '' : 's'} ago';
  if (since.inHours < 1) return count(since.inMinutes, 'minute');
  if (since.inHours < 12 || date.day == now.day && since.inDays == 0) {
    return count(since.inHours, 'hour');
  }
  final day = relativeDay(date);
  return day == 'Yesterday' ? 'yesterday' : 'on $day';
}

/// "2.7M", "78K", "940".
String compactCount(int n) {
  String trim(double v) => v >= 10
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  if (n >= 1000000) return '${trim(n / 1000000)}M';
  if (n >= 1000) return '${trim(n / 1000)}K';
  return '$n';
}

/// "1.4 GB", "700 MB": binary units, one decimal below ten.
String sizeLabel(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final n = i == 0 || v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '$n ${units[i]}';
}

/// Player-style clock: "48:12" or "1:34:00".
String clockLabel(Duration d) {
  String two(int v) => v.toString().padLeft(2, '0');
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// Duration stamp on artwork: "52m", "1h 34m".
String stampLabel(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h == 0 ? '${m}m' : '${h}h ${m}m';
}

/// "12,480": exact counts people read rather than compare at a glance.
/// Time left for [remaining] bytes at [bytesPerSecond], e.g. `4m 12s
/// left`; null while nothing is moving.
String? etaLabel(int remaining, double bytesPerSecond) {
  if (bytesPerSecond <= 0 || remaining <= 0) return null;
  final s = (remaining / bytesPerSecond).round();
  final text = s < 60
      ? '${s}s'
      : s < 3600
      ? '${s ~/ 60}m ${s % 60}s'
      : s < 86400
      ? '${s ~/ 3600}h ${(s % 3600) ~/ 60}m'
      : '${s ~/ 86400}d ${(s % 86400) ~/ 3600}h';
  return '$text left';
}

String groupedCount(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// `100+ seeders` when the site stops counting there.
String seedersLabel(TorrentRelease r) =>
    '${groupedCount(r.seeders)}'
    '${r.seederCount == SeederCount.capped ? '+' : ''} seeders';

/// How long a title runs: a movie's runtime, or a series' season count
/// once its details are known.
String? lengthLabel(ImdbTitle t, [ImdbTitleDetails? details]) {
  if (t.canHaveEpisodes == true) {
    final n = details?.seasons.length ?? 0;
    return n == 0 ? null : (n == 1 ? '1 season' : '$n seasons');
  }
  final s = t.runtimeSeconds;
  return s == null ? null : durationLabel(Duration(seconds: s));
}

/// "Mar 4, 2024": a full calendar date, for facts rather than recency.
String dateLabel(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';
