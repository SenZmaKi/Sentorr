import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

final _log = Logger('sentorr.state_clock');

/// The largest revision JSON carries exactly on every platform. Revisions
/// beyond it, or negative, come only from corrupt or hostile state.
const maxRevision = 9007199254740991; // 2^53 - 1

bool isValidRevision(int revision) => revision >= 0 && revision <= maxRevision;

/// A saved or received [record]'s revision: zero when it has none, null
/// when it is out of range, so the record is skipped rather than merged
/// with a revision that would win every comparison or pin the clock.
int? revisionFromJson(Object? value, String record) {
  if (value is! int) return 0;
  if (isValidRevision(value)) return value;
  _log.warning('Skipping $record with out-of-range revision $value');
  return null;
}

final stateClockProvider = Provider<StateClock>((ref) => StateClock());

/// Lamport revisions are independent of device wall clocks. Every local
/// change advances past all revisions observed in persisted or received state.
class StateClock {
  int _latest = 0;
  int get current => _latest;
  void observe(Iterable<int> revisions) {
    for (final revision in revisions) {
      if (!isValidRevision(revision)) {
        // One corrupt revision would otherwise pin or overflow the clock.
        _log.warning('Ignoring out-of-range revision $revision');
        continue;
      }
      if (revision > _latest) _latest = revision;
    }
  }

  int next() {
    if (_latest >= maxRevision) throw StateError('Revision clock exhausted');
    return ++_latest;
  }
}

/// Version-one state has no revision; preserve its historical time ordering
/// until a new local event upgrades it. Ties on upgraded state are resolved
/// by the caller's deterministic content ordering.
int compareRevision(int a, DateTime? at, int b, DateTime? bt) {
  if (a != 0 || b != 0) return a.compareTo(b);
  return at == null
      ? (bt == null ? 0 : -1)
      : (bt == null ? 1 : at.compareTo(bt));
}

Map<String, int> removalRevisionsFromJson(Object? json) => {
  if (json is List)
    for (final r in json)
      if (r case {'key': final String key, 'revision': final int revision}
          when isValidRevision(revision))
        key: revision,
};
