import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/offline_warmup.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/net/online.dart';

import '../support/settle_downloads.dart' show settleUntil;
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

class _Online extends OnlineNotifier {
  @override
  bool build() => true;
}

class _NoImages extends Fake implements CacheManager {}

/// Holds the first details request until the test releases it.
class _GatedImdb extends FakeImdbRepository {
  final gate = Completer<void>();
  final requested = <String>[];

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    requested.add(id);
    await gate.future;
    return super.getTitleDetails(id);
  }
}

LibraryEntry _entry(int n) => LibraryEntry(
  item: PlaybackItem(title: fakeTitle(n)),
  downloadId: 'd$n',
  release: fakeRelease(n),
  fileIndex: 0,
  path: '${Directory.systemTemp.path}/sentorr-warmup-$n.mkv',
  addedAt: DateTime(2026),
);

void main() {
  test('titles added while warming are warmed once it finishes', () async {
    final imdb = _GatedImdb();
    final container = ProviderContainer(
      overrides: [
        ...libraryOverrides([_entry(1)]),
        imdbRepositoryProvider.overrideWithValue(imdb),
        onlineProvider.overrideWith(_Online.new),
        // The fake titles have no artwork, so nothing is cached.
        imageCacheProvider.overrideWithValue(_NoImages()),
      ],
    );
    addTearDown(container.dispose);
    container.read(offlineWarmupProvider);
    await settleUntil(() => imdb.requested.isNotEmpty);
    await container.read(libraryProvider.notifier).add(_entry(3));
    imdb.gate.complete();
    await settleUntil(() => imdb.requested.contains('tt3'));
    expect(imdb.requested, ['tt1', 'tt3']);
  });
}
