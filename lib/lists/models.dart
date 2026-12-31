import '../imdb/models.dart';
import '../shared/state_clock.dart';
import '../watching/title_codec.dart';

/// Where a movie or series stands with the viewer. Playing something moves
/// it to [watching], or [rewatching] once [completed]; finishing a movie or
/// the last episode of an ended series moves it to [completed].
enum WatchStatus {
  watching('Watching'),
  rewatching('Rewatching'),
  planned('Plan to watch'),
  paused('Paused'),
  dropped('Dropped'),
  completed('Completed');

  const WatchStatus(this.label);
  final String label;

  static WatchStatus? byName(Object? name) =>
      values.where((s) => s.name == name).firstOrNull;
}

/// A title on one of the viewer's lists. A null [status] is a removal,
/// kept so synced devices and backups do not bring the title back.
class ListEntry {
  const ListEntry({
    required this.title,
    required this.status,
    required this.updatedAt,
    this.revision = 0,
    int rewatches = 0,
    this.rewatchedAt = const {},
  }) : countedRewatches = rewatches;

  final ImdbTitle title;
  final WatchStatus? status;
  final DateTime updatedAt;
  final int revision;

  /// Rewatches from before each one kept its time.
  final int countedRewatches;

  /// When the viewer finished it again after completing it. Times rather
  /// than a count, so devices that were apart add theirs up.
  final Set<DateTime> rewatchedAt;

  int get rewatches => countedRewatches + rewatchedAt.length;

  String get id => title.id;
  bool get removed => status == null;

  ListEntry copyWith({
    ImdbTitle? title,
    int? countedRewatches,
    Set<DateTime>? rewatchedAt,
  }) => ListEntry(
    title: title ?? this.title,
    status: status,
    updatedAt: updatedAt,
    revision: revision,
    rewatches: countedRewatches ?? this.countedRewatches,
    rewatchedAt: rewatchedAt ?? this.rewatchedAt,
  );

  Map<String, dynamic> toJson() => {
    'title': titleToJson(title),
    'status': status?.name,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    if (revision != 0) 'revision': revision,
    if (countedRewatches != 0) 'rewatches': countedRewatches,
    if (rewatchedAt.isNotEmpty)
      'rewatchedAt': [
        for (final at in rewatchedAt.toList()..sort())
          at.toUtc().toIso8601String(),
      ],
  };

  /// Null when [json] is not a record, so one bad record is skipped.
  static ListEntry? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final title = titleFromJson(json['title']);
    final at = DateTime.tryParse(json['updatedAt'] as String? ?? '');
    final status = WatchStatus.byName(json['status']);
    if (title == null || at == null) return null;
    if (status == null && json['status'] != null) return null;
    final revision = revisionFromJson(json['revision'], 'list entry');
    if (revision == null) return null;
    return ListEntry(
      title: title,
      status: status,
      updatedAt: at.toLocal(),
      revision: revision,
      rewatches: json['rewatches'] is int ? json['rewatches'] as int : 0,
      rewatchedAt: {
        if (json['rewatchedAt'] case final List times)
          for (final time in times.whereType<String>())
            ?DateTime.tryParse(time)?.toUtc(),
      },
    );
  }
}
