import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/collections/providers.dart';
import 'package:sentorr/collections/repository.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/playback.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/tmdb/client.dart';

import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_paths.dart';
import '../support/json_adapter.dart';
import '../support/fake_torrents.dart';

void main() {
  test(
    'downloaded and listed movies are placed, and play on offline',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final paths = await temporaryAppPaths();
      final tmdb = JsonAdapter((request) {
        final n = int.parse(request.uri.pathSegments.last.substring(2));
        return (
          200,
          {
            'id': n,
            'imdb_id': 'tt$n',
            'release_date': '200$n-01-01',
            if (n < 5) 'belongs_to_collection': {'id': 295, 'name': 'Pirates'},
          },
        );
      });
      final imdb = FakeImdbRepository();
      final store = JsonFileStore(paths.collectionsFile);
      LibraryEntry downloaded(int n) {
        final file = File('${paths.rootDirectory.path}/$n.mkv')..createSync();
        return LibraryEntry(
          item: PlaybackItem(title: fakeTitle(n)),
          downloadId: 'd$n',
          release: fakeRelease(n),
          fileIndex: 0,
          path: file.path,
          addedAt: DateTime(2026),
        );
      }

      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          imdbRepositoryProvider.overrideWithValue(imdb),
          collectionsProvider.overrideWithValue(
            Collections(store, TmdbClient(tmdb.dio, token: 't'), imdb),
          ),
          downloadsProvider.overrideWith((ref) => Stream.value(const [])),
          ...libraryOverrides([
            for (final n in [4, 1, 3, 7]) downloaded(n),
          ]),
          ...watchListsOverrides([
            for (final t in [fakeTitle(2), fakeTitle(6, series: true)])
              ListEntry(
                title: t,
                status: WatchStatus.planned,
                updatedAt: DateTime(2026),
              ),
          ]),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(() => store.flushed);
      final regrouped = <int>[];
      container.listen(
        collectionPlacesProvider,
        (_, places) => regrouped.add(places.length),
      );
      for (var i = 0; i < 100 && regrouped.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(container.read(collectionPlacesProvider).keys.toSet(), {
        'tt1',
        'tt2',
        'tt3',
        'tt4',
      });
      expect(regrouped, [4], reason: 'told once, not film by film');
      // The series on the list is not asked about.
      expect(tmdb.requests, hasLength(5));

      // tt2 is only listed; what is downloaded plays in release order from
      // wherever the viewer starts.
      PlayQueue? offline(int n) => container.read(
        Provider((ref) => downloadedQueue(ref, PlayTitle(fakeTitle(n)))),
      );
      for (final (n, index) in [(1, 0), (4, 2)]) {
        final queue = offline(n)!;
        expect([for (final i in queue.items) i.id], ['tt1', 'tt3', 'tt4']);
        expect(queue.index, index);
        expect(queue.kind, QueueKind.collection);
      }
      expect(offline(7), isNull);

      // A movie listed later is asked about on its own.
      await container
          .read(watchListsProvider.notifier)
          .set(fakeTitle(8), WatchStatus.planned);
      for (var i = 0; i < 100 && tmdb.requests.length < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(tmdb.requests.last.uri.pathSegments.last, 'tt8');
      expect(tmdb.requests, hasLength(6));
    },
  );
}
