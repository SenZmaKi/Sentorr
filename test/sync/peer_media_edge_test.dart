import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/sync/elsewhere.dart';
import 'package:sentorr/sync/identity.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/peer_source.dart';
import 'package:sentorr/sync/peers.dart';

import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';

final _item = PlaybackItem(
  title: ImdbTitle(id: 'tt8', title: 'Movie'),
);

PeerMedia _media({String? version, int? buffered, bool cached = false}) =>
    PeerMedia(
      item: _item,
      size: 10,
      name: 'Movie.mkv',
      release: fakeRelease(4),
      fileIndex: 0,
      version: version,
      bufferedBytes: buffered,
      cached: cached,
    );

void main() {
  test('a replaced finished file is a different Elsewhere', () {
    final old = Elsewhere.finished('d', 'Laptop', _media(version: 'a'));
    expect(old, Elsewhere.finished('d', 'Laptop', _media(version: 'a')));
    expect(old, isNot(Elsewhere.finished('d', 'Laptop', _media(version: 'b'))));
    expect(old, isNot(Elsewhere.finished('d', 'Desk', _media(version: 'a'))));
  });

  test('stream offers without buffered bytes do not break lookup', () {
    final identity = DeviceIdentity.generate('Laptop');
    final c = ProviderContainer(
      overrides: [
        ...syncOverrides(
          devices: [
            PairedDevice(
              id: identity.id,
              name: identity.name,
              certificatePem: identity.certificatePem,
              pairedAt: DateTime(2026),
            ),
          ],
        ),
        peersProvider.overrideWith(
          () => FixedPeers({
            identity.id: PeerStatus(
              online: true,
              streams: [_media(cached: true), _media(cached: true)],
            ),
          }),
        ),
      ],
    );
    addTearDown(c.dispose);
    final lookup = Provider(
      (ref) => sharedPeerSource(ref, ref.read(peersProvider), _item),
    );
    expect(() => c.read(lookup), returnsNormally);
  });
}
