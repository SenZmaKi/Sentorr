import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../library/playback.dart';
import '../../player/stream/offline_source.dart';
import '../../torrents/resolution_models.dart';
import '../devices.dart';
import '../peer_file.dart';
import '../service.dart';
import 'commands.dart';
import 'offer.dart';

final _log = Logger('sentorr.sync.move');

/// Which bytes to go on from here with what a device offers.
typedef MoveMedia = OfflineSource Function(MoveOffer offer, String from);

final moveMediaProvider = Provider<MoveMedia>(
  (ref) =>
      (offer, from) => _choose(ref, offer, from),
);

/// This device's own finished file; its own torrent, when what played there
/// came from here; else the copy on the device that has it. Throws a
/// [MoveProblem] when there is none.
OfflineSource _choose(Ref ref, MoveOffer offer, String from) {
  final own = offlineSourceFor(ref, offer.item);
  if (own is LocalFile) {
    _log.info('Moving here to the file on this device');
    if (offer.caption != null && own.fileKey != offer.media.fileKey) {
      _log.info('Its added captions stay behind: this is another file');
    }
    return own;
  }
  final holder = offer.holder ?? from;
  final devices = ref.read(devicesProvider);
  if (holder == devices.identity.id) {
    _log.info('Moving back to the torrent on this device');
    return CachedPlayback(
      TorrentCandidate(
        release: offer.media.release,
        score: 0,
        qualityScore: 0,
        availabilityScore: 0,
        sizeScore: 0,
        requiresFileSelection: false,
      ),
      offer.media.fileIndex,
    );
  }
  final name = devices.byId(holder)?.name;
  if (name == null) {
    throw const MoveProblem(
      'The video is on a device that is not paired with this one.',
    );
  }
  final file = peerFileForOffer(
    ref.read(syncServiceProvider),
    holder,
    name,
    offer.media,
  );
  if (file == null) throw MoveProblem('$name is out of reach.');
  return switch (offer.caption) {
    final caption? => file.withCaption(
      data: caption.data,
      title: caption.title,
      enabled: offer.tracks.captionsEnabled,
    ),
    null => file,
  };
}
