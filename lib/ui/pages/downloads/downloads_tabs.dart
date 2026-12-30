import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../components/app_shell.dart';

enum DownloadsTab { ongoing, complete, smart }

/// The tab the viewer picked; null follows what there was when the page
/// opened. Opening the Downloads page forgets the pick, so it lands where
/// things are happening.
final downloadsTabProvider =
    NotifierProvider<DownloadsTabNotifier, DownloadsTab?>(
      DownloadsTabNotifier.new,
    );

class DownloadsTabNotifier extends Notifier<DownloadsTab?> {
  /// Where the page opened. It stays there however the lists change, so
  /// nothing moves under the viewer as a download finishes.
  DownloadsTab? _opened;

  @override
  DownloadsTab? build() {
    ref.listen(appDestinationProvider, (previous, next) {
      if (next == AppDestination.downloads &&
          previous != AppDestination.downloads) {
        _opened = null;
        state = null;
      }
    });
    return null;
  }

  /// Also when null stays null: the page opens anew.
  @override
  bool updateShouldNotify(DownloadsTab? previous, DownloadsTab? next) => true;

  void pick(DownloadsTab tab) => state = tab;

  /// The tab to open on: [best] until [known], when there is enough to
  /// settle on it.
  DownloadsTab open(DownloadsTab best, {required bool known}) {
    if (known) return _opened ??= best;
    return _opened ?? best;
  }
}
