import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/sync/move/commands.dart';
import 'package:sentorr/sync/move/offer.dart';
import 'package:sentorr/sync/move/target_media.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/fake_library.dart';
import '../../support/fake_sync.dart';
import '../../support/fake_torrents.dart';

void main() {
  final item = PlaybackItem(
    title: ImdbTitle(id: 'tt1', title: 'Film'),
  );
  OfflineSource choose({required String holder, List<LibraryEntry>? library}) {
    final container = ProviderContainer(
      overrides: [
        ...syncOverrides(id: 'phone'),
        ...libraryOverrides(library ?? const []),
      ],
    );
    addTearDown(container.dispose);
    return container.read(moveMediaProvider)(
      MoveOffer(
        media: PeerMedia.buffered(
          item: item,
          size: 100,
          name: 'film.mkv',
          release: fakeRelease(1),
          fileIndex: 2,
          bufferedBytes: 10,
        ),
        anchor: const PositionAnchor(
          position: Duration.zero,
          rate: 1,
          at: Duration.zero,
        ),
        duration: const Duration(hours: 1),
        holder: holder,
      ),
      'tv',
    );
  }

  test('a torrent that plays on the TV from here goes on from here', () {
    final source = choose(holder: 'phone') as CachedPlayback;
    expect(source.torrent.release.infoHash, fakeRelease(1).infoHash);
    expect(source.fileIndex, 2);
  });

  test('one on a device not paired with this one says so', () {
    expect(() => choose(holder: 'laptop'), throwsA(isA<MoveProblem>()));
  });
}
