import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../library/notifier.dart';
import '../lists/notifier.dart';
import '../settings/notifier.dart';
import '../watching/notifier.dart';
import 'continuity_presence.dart';
import 'discord_presence.dart';
import 'engine.dart';
import 'engine_settings.dart';
import 'engine_tracking.dart';
import 'session.dart';
import 'warm/provider.dart';

final _log = Logger('sentorr.player');

/// Lives while the player page is mounted and follows the session's current
/// item, streaming the torrent chosen for it or the best one found.
final playbackEngineProvider = Provider.autoDispose<PlaybackEngine>((ref) {
  // One prepared for this session is open already; opening it below does
  // nothing.
  final engine =
      ref.read(warmPlaybackProvider).adopt(ref.read(playerSessionProvider)) ??
      createPlaybackEngine(ref);
  followPlaybackSettings(ref, engine);
  registerContinuityPlayer(ref, engine);
  registerDiscordPresence(ref, engine);
  // Subtitles saved for a download while it plays show up at once.
  ref.listen(libraryProvider, (_, library) {
    final id = engine.streaming.item?.id;
    if (library.any((e) => e.id == id && e.subtitles?.isNotEmpty == true)) {
      unawaited(engine.streaming.showSavedSubtitles());
    }
  });
  var activeSession = ref.read(playerSessionProvider);
  ref.listen(playerSessionProvider, (_, session) => activeSession = session);
  // Before any item opens: a recovered or handed-over session waits paused.
  ref.listen(playerSessionProvider.select((s) => s?.request), (_, request) {
    if (request == null) return;
    engine.intent.wanted = ref.read(playerSessionProvider)!.autoplay;
  }, fireImmediately: true);
  final tracking = trackPlayback(ref, engine, () => activeSession);
  engine.beforeDispose = tracking.dispose;
  ref.onDispose(engine.dispose);
  final history = ref.read(watchHistoryProvider.notifier);
  final lists = ref.read(watchListsProvider.notifier);
  final started = <String>{};
  Object? openedRequest;
  ref.listen(playerSessionProvider.select((s) => s?.current), (_, item) {
    tracking.progress.item = item;
    if (item == null) return;
    lists.started(item);
    final session = ref.read(playerSessionProvider);
    if (!identical(openedRequest, session?.request)) {
      openedRequest = session?.request;
      started.clear();
    }
    // Taken off the lists, a title is offered as new and starts as new.
    final resume =
        ref
            .read(removedListTitlesProvider)
            .contains((item.series ?? item.title).id)
        ? null
        : history.resumePoint(
            item.id,
            settings: ref.read(settingsProvider).streaming,
          );
    final firstOpen = started.add(item.id);
    unawaited(
      engine
          .open(
            item,
            requestKey: session?.request,
            torrent: session?.torrents[item.id],
            options: session?.options[item.id],
            source: firstOpen ? session?.sourceFor(item.id) : null,
            pinSource: session?.pinSource ?? false,
            remembered: firstOpen && session?.rememberedItem == item.id,
            start: firstOpen ? session?.starts[item.id] ?? resume : resume,
          )
          .catchError((Object error, StackTrace stack) {
            _log.warning('Could not open $item', error, stack);
          }),
    );
  }, fireImmediately: true);
  return engine;
});
