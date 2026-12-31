import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/download_place.dart';
import '../../components/link_destination.dart';
import '../../components/remote/remote.dart';
import 'downloads_tabs.dart';

/// Something on the Downloads page a link can land on: [isAt] says whether
/// it is the place the link named. A TV remote's focus lands there too.
class DownloadDestination extends ConsumerStatefulWidget {
  const DownloadDestination({
    super.key,
    required this.isAt,
    required this.child,
  });

  final bool Function(DownloadPlace place) isAt;
  final Widget child;

  @override
  ConsumerState<DownloadDestination> createState() =>
      _DownloadDestinationState();
}

class _DownloadDestinationState extends ConsumerState<DownloadDestination> {
  final _spot = GlobalKey<FocusSpotState>();

  bool _take(DownloadsReveal reveal) {
    final taken = ref.read(downloadsRevealProvider.notifier).take(reveal);
    if (taken) _spot.currentState?.focus();
    return taken;
  }

  @override
  Widget build(BuildContext context) {
    final reveal = ref.watch(
      readyDownloadsRevealProvider.select(
        (r) => r != null && widget.isAt(r.place) ? r : null,
      ),
    );
    return LinkDestination(
      request: reveal,
      onReveal: reveal == null ? null : () => _take(reveal),
      child: FocusSpot(key: _spot, child: widget.child),
    );
  }
}
