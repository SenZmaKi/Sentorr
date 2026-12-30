import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'models.dart';

final _log = Logger('sentorr.library.deferred');

/// A library entry being deleted, or waiting to be until its file is no
/// longer read.
class PendingRemoval {
  const PendingRemoval(this.entry, {this.waitsFor});
  final LibraryEntry entry;

  /// Why it waits, e.g. "it is playing"; null while it is being deleted.
  final String? waitsFor;
}

/// Entries on their way out, by item id, so their rows can say so.
final pendingRemovalsProvider =
    NotifierProvider<PendingRemovals, Map<String, PendingRemoval>>(
      PendingRemovals.new,
    );

class PendingRemovals extends Notifier<Map<String, PendingRemoval>> {
  @override
  Map<String, PendingRemoval> build() => const {};

  void set(PendingRemoval removal) =>
      state = {...state, removal.entry.id: removal};

  void end(String id) {
    if (state.containsKey(id)) state = {...state}..remove(id);
  }
}

/// Library removals waiting for their file to stop being read, e.g. by the
/// player. Checked every [interval]; each is removed as it was asked once
/// nothing reads it, unless it was replaced meanwhile.
class DeferredRemovals {
  DeferredRemovals(
    this._remove, {
    required this.inUse,
    this.interval = const Duration(seconds: 5),
  });

  final Future<void> Function(
    LibraryEntry entry,
    bool Function(LibraryEntry current)? still,
  )
  _remove;

  /// Why the entry's file is still read, or null.
  final String? Function(LibraryEntry entry) inUse;
  final Duration interval;

  final _waiting = <String, (LibraryEntry, bool Function(LibraryEntry)?)>{};
  Timer? _timer;
  bool _checking = false;

  /// Entries waiting for their file to be let go.
  Iterable<LibraryEntry> get waiting => _waiting.values.map((w) => w.$1);

  void defer(
    LibraryEntry entry,
    String reason, {
    bool Function(LibraryEntry current)? still,
  }) {
    _log.info('Deleting ${entry.item} once nothing reads it: $reason');
    _waiting[entry.id] = (entry, still);
    _timer ??= Timer.periodic(interval, (_) => unawaited(check()));
  }

  /// Withdraws [id]'s removal; false when none waits.
  bool keep(String id) {
    final waited = _waiting.remove(id) != null;
    if (_waiting.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
    return waited;
  }

  /// Removes those nothing reads any more.
  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      for (final (entry, still) in _waiting.values.toList()) {
        // Withdrawn while an earlier one was removed.
        if (!identical(_waiting[entry.id]?.$1, entry)) continue;
        if (inUse(entry) != null) continue;
        _waiting.remove(entry.id);
        try {
          await _remove(entry, still);
        } on Object catch (error) {
          _log.warning('Could not delete ${entry.item} after its use', error);
        }
      }
    } finally {
      _checking = false;
      if (_waiting.isEmpty) {
        _timer?.cancel();
        _timer = null;
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _waiting.clear();
  }
}
