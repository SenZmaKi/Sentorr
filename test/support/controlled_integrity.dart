import 'dart:async';

import 'package:sentorr/library/integrity.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';

class ControlledIntegrity extends LibraryIntegrity {
  ControlledIntegrity(super.ref);
  final pending = <Completer<IntegrityResult>>[];
  int recoveries = 0;
  bool replaceRecord = false;
  OnIntegrityProgress? onProgress;
  @override
  Future<IntegrityResult> check(
    LibraryEntry entry, {
    OnIntegrityProgress? onProgress,
  }) {
    this.onProgress = onProgress;
    final done = Completer<IntegrityResult>();
    pending.add(done);
    return done.future;
  }

  @override
  Future<void> recover(LibraryEntry entry) async {
    recoveries++;
    if (replaceRecord) {
      await ref
          .read(libraryProvider.notifier)
          .add(
            LibraryEntry(
              item: entry.item,
              downloadId: 'recovery',
              release: entry.release,
              fileIndex: entry.fileIndex,
              path: entry.path,
              addedAt: entry.addedAt,
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }
}
