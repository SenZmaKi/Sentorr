import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../../torrents/route_status.dart';
import 'stage_states.dart';

extension RouteStream on StreamStatus {
  /// Whether it comes from a torrent, which a VPN or proxy can hold back,
  /// rather than a file here or a paired device.
  bool get usesRoute => localFile == null && peer == null;
}

/// The opening cover, saying when the torrent waits on a VPN or proxy.
class StreamOpeningCover extends ConsumerWidget {
  const StreamOpeningCover({
    super.key,
    required this.subject,
    required this.stream,
    this.label,
  });

  final ImdbTitle subject;
  final StreamStatus? stream;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problem = label != '' && (stream?.usesRoute ?? false)
        ? ref.watch(torrentRouteProblemProvider)
        : null;
    return OpeningCover(subject: subject, label: problem ?? label);
  }
}
