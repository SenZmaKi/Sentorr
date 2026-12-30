import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/download_place.dart';
import '../../components/link_destination.dart';
import 'downloads_tabs.dart';

/// Something on the Downloads page a link can land on: [isAt] says whether
/// it is the place the link named.
class DownloadDestination extends ConsumerWidget {
  const DownloadDestination({
    super.key,
    required this.isAt,
    required this.child,
  });

  final bool Function(DownloadPlace place) isAt;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reveal = ref.watch(
      readyDownloadsRevealProvider.select(
        (r) => r != null && isAt(r.place) ? r : null,
      ),
    );
    return LinkDestination(
      request: reveal,
      onReveal: reveal == null
          ? null
          : () => ref.read(downloadsRevealProvider.notifier).take(reveal),
      child: child,
    );
  }
}
