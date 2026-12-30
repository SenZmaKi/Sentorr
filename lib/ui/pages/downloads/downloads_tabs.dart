import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../downloads/manager.dart';
import '../../../library/download_place.dart';
import '../../components/app_shell.dart';
import '../../shared/player_view.dart';

enum DownloadsTab { ongoing, complete, smart }

/// One use of a link to [place]; the same place again is a new one.
class DownloadsReveal {
  DownloadsReveal(this.place);
  final DownloadPlace place;
}

/// What a link into Downloads still has to scroll to, until a row takes it,
/// the viewer goes elsewhere or it turns out to be gone.
final downloadsRevealProvider =
    NotifierProvider<DownloadsRevealNotifier, DownloadsReveal?>(
      DownloadsRevealNotifier.new,
    );

class DownloadsRevealNotifier extends Notifier<DownloadsReveal?> {
  @override
  DownloadsReveal? build() {
    ref.listen(appDestinationProvider, (_, next) {
      if (next != AppDestination.downloads) clear();
    });
    return null;
  }

  void show(DownloadPlace place) => state = DownloadsReveal(place);

  /// Takes [reveal]; false when it was answered already.
  bool take(DownloadsReveal reveal) {
    if (!identical(state, reveal)) return false;
    state = null;
    return true;
  }

  void clear() {
    if (state != null) state = null;
  }
}

/// The reveal to act on: held until downloads load, as anything with a
/// file looks finished before then.
final readyDownloadsRevealProvider = Provider<DownloadsReveal?>(
  (ref) => ref.watch(downloadsProvider.select((d) => d.hasValue || d.hasError))
      ? ref.watch(downloadsRevealProvider)
      : null,
);

extension ShowDownloads on WidgetRef {
  /// Opens Downloads, at [place] when given, in whichever tab has it.
  void showDownloads([DownloadPlace? place]) {
    read(playerViewProvider.notifier).uncover();
    final reveal = read(downloadsRevealProvider.notifier);
    read(appDestinationProvider.notifier).go(AppDestination.downloads);
    read(downloadsTabProvider.notifier).follow();
    place == null ? reveal.clear() : reveal.show(place);
  }
}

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
        follow();
      }
    });
    return null;
  }

  /// Also when null stays null: the page opens anew.
  @override
  bool updateShouldNotify(DownloadsTab? previous, DownloadsTab? next) => true;

  void pick(DownloadsTab tab) {
    ref.read(downloadsRevealProvider.notifier).clear();
    state = tab;
  }

  /// Follows what there is again, as when the page opens.
  void follow() {
    _opened = null;
    state = null;
  }

  /// The page opened on [tab], where a link's target is.
  DownloadsTab land(DownloadsTab tab) => _opened = tab;

  /// The tab to open on: [best] until [known], when there is enough to
  /// settle on it.
  DownloadsTab open(DownloadsTab best, {required bool known}) {
    if (known) return _opened ??= best;
    return _opened ?? best;
  }
}
