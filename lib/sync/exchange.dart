import 'dart:convert';

import '../following/models.dart';
import '../shared/state_clock.dart';
import 'payload.dart';

export '../shared/state_clock.dart' show maxRevision;

/// Decode all parts before applying any records. Compatibility declarations
/// alone do not prove a payload actually has the declared wire shape.
class SyncExchange {
  const SyncExchange(this.state, this.library);
  final SyncPayload state;
  final PeerLibrary library;

  factory SyncExchange.decode(Map<String, dynamic> json) {
    final following = json['following'];
    final lists = json['lists'];
    final library = json['library'];
    if (json['watch'] is! String ||
        following is! Map<String, dynamic> ||
        following['series'] is! List ||
        following['removed'] is! List ||
        lists is! Map<String, dynamic> ||
        lists['entries'] is! List ||
        library is! Map<String, dynamic> ||
        library['revision'] is! String ||
        library['media'] is! List ||
        library['downloads'] is! List) {
      throw const FormatException('The device sent an invalid sync exchange');
    }
    // Checked on the wire: parsing skips such records one by one, but a
    // device sending any is refused as a whole.
    if (!_rawRevisionsInRange([
      following,
      lists,
      _decodeWatch(json['watch']),
    ])) {
      throw const FormatException('The device sent an out-of-range revision');
    }
    if (!(following['series'] as List).every(FollowedSeries.isValid)) {
      throw const FormatException('The device sent unreadable watched marks');
    }
    final state = SyncPayload.fromJson(json);
    if (!revisionsInRange(state)) {
      throw const FormatException('The device sent an out-of-range revision');
    }
    return SyncExchange(state, PeerLibrary.fromJson(library));
  }
}

bool revisionsInRange(SyncPayload state) => [
  ...state.watch.entries.map((e) => e.revision),
  ...state.watch.removalRevisions.values,
  ...state.following.removalRevisions.values,
  for (final s in state.following.series) ...s.revisions,
  ...state.lists.entries.map((e) => e.revision),
].every(isValidRevision);

Object? _decodeWatch(Object? watch) {
  try {
    return watch is String ? jsonDecode(watch) : null;
  } on FormatException {
    return null; // Refused with its own message when parsed.
  }
}

/// Whether every revision field anywhere in [json] is in range.
bool _rawRevisionsInRange(Object? json) => switch (json) {
  Map() => json.entries.every(
    (e) =>
        (e.key is String &&
                (e.key as String).toLowerCase().endsWith('revision') &&
                e.value is int
            ? isValidRevision(e.value as int)
            : true) &&
        _rawRevisionsInRange(e.value),
  ),
  List() => json.every(_rawRevisionsInRange),
  _ => true,
};
