import 'dart:math' as math;

import '../following/models.dart';
import '../imdb/models.dart';
import 'models.dart';

/// The watch history as the viewer looks back on it: every viewing of each
/// movie and episode by when it was, rather than by what comes next.

extension LoggedEntry on WatchEntry {
  ImdbTitle get show => series ?? title;

  /// Whether the viewer saw it through, by the rule that says what resumes.
  bool get seen =>
      isEpisode ? progress >= FollowedSeries.caughtUpFraction : finished;

  /// How far into it they got.
  Duration get watched => position > duration ? duration : position;
}

Duration watchedIn(Iterable<WatchEntry> entries) =>
    entries.fold(Duration.zero, (sum, e) => sum + e.watched);

/// A length of calendar time, in local days.
enum HistoryUnit {
  day,
  week,
  month;

  /// When the one holding [at] began. Weeks begin on Monday.
  DateTime startOf(DateTime at) => switch (this) {
    day => DateTime(at.year, at.month, at.day),
    week => DateTime(at.year, at.month, at.day - (at.weekday - 1)),
    month => DateTime(at.year, at.month),
  };

  /// The start [by] units on from [start]. Counted in dates, as a day is not
  /// always 24 hours.
  DateTime step(DateTime start, int by) => switch (this) {
    day => DateTime(start.year, start.month, start.day + by),
    week => DateTime(start.year, start.month, start.day + by * 7),
    month => DateTime(start.year, start.month + by),
  };
}

/// One day, week or month.
typedef HistorySpan = ({HistoryUnit unit, DateTime start});

extension SpanContents on HistorySpan {
  bool holds(DateTime at) => unit.startOf(at) == start;
}

/// What was watched in one [span], oldest first.
class HistoryColumn {
  HistoryColumn(this.span, this.entries) : watched = watchedIn(entries);

  final HistorySpan span;
  final List<WatchEntry> entries;
  final Duration watched;
}

/// Every day from the first of [entries] to [now], empty ones included; or
/// every week, or every month, once there would be more than [most]. A new
/// history is led by empty days, so it does not fill the whole width.
List<HistoryColumn> historyColumns(
  List<WatchEntry> entries, {
  required int most,
  required DateTime now,
}) {
  if (entries.isEmpty) return const [];
  const least = 14;
  var first = entries.first.updatedAt, last = now;
  for (final e in entries) {
    if (e.updatedAt.isBefore(first)) first = e.updatedAt;
    // Another device's clock may run ahead.
    if (e.updatedAt.isAfter(last)) last = e.updatedAt;
  }
  for (final unit in HistoryUnit.values) {
    final end = unit.startOf(last);
    final starts = <DateTime>[];
    for (
      var at = end;
      !at.isBefore(unit.startOf(first)) ||
          starts.length < math.min(least, most);
      at = unit.step(at, -1)
    ) {
      starts.add(at);
      if (starts.length > most && unit != HistoryUnit.month) break;
    }
    if (starts.length > most && unit != HistoryUnit.month) continue;
    final held = <DateTime, List<WatchEntry>>{};
    for (final e in entries) {
      (held[unit.startOf(e.updatedAt)] ??= []).add(e);
    }
    return [
      for (final start in starts.reversed)
        HistoryColumn(
          (unit: unit, start: start),
          (held[start] ?? [])
            ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt)),
        ),
    ];
  }
  return const [];
}

/// A movie, or episodes of one series watched one after another in a day.
class HistoryRun {
  HistoryRun(this.day, this.entries);

  final DateTime day;

  /// Newest first.
  final List<WatchEntry> entries;

  WatchEntry get latest => entries.first;
  ImdbTitle get show => latest.show;
  bool get single => entries.length == 1;

  /// Stays the same as more episodes join it.
  late final String id =
      'run/${day.toIso8601String()}/${entries.last.viewingKey}';
}

/// What was watched on one [day], newest first.
class HistoryDay {
  HistoryDay(this.day, this.runs);

  final DateTime day;
  final List<HistoryRun> runs;

  late final Duration watched = watchedIn(runs.expand((r) => r.entries));
}

/// [entries] by day, newest first.
List<HistoryDay> historyDays(List<WatchEntry> entries) {
  final sorted = [...entries]
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final days = <HistoryDay>[];
  for (final e in sorted) {
    final day = HistoryUnit.day.startOf(e.updatedAt);
    if (days.lastOrNull?.day != day) days.add(HistoryDay(day, []));
    final runs = days.last.runs;
    if (e.isEpisode && runs.lastOrNull?.latest.key == e.key) {
      runs.last.entries.add(e);
    } else {
      runs.add(HistoryRun(day, [e]));
    }
  }
  return days;
}
