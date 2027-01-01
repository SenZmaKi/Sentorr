import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/session.dart';
import '../../../sync/move/notifier.dart';
import '../../../sync/places.dart';
import '../../../sync/session/shared_session.dart';
import '../../components/buttons.dart';
import '../../shared/theme/theme.dart';
import 'home_layout.dart';

/// On a TV, which docks no player for it: brings what another device plays
/// to this one.
class BringHere extends ConsumerWidget {
  const BringHere({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = HomeLayout.of(context);
    if (!layout.tv ||
        ref.watch(playerSessionProvider.select((s) => s != null))) {
      return const SizedBox.shrink();
    }
    final place = ref.watch(playbackPlacesProvider).where((p) {
      final session = p.session;
      return p.inReach &&
          session != null &&
          session.status != SessionStatus.failed &&
          session.status != SessionStatus.ended;
    }).firstOrNull;
    if (place == null) return const SizedBox.shrink();
    final preparing = ref.watch(
      moveProvider.select((s) => s.preparing != null),
    );
    return Padding(
      padding: layout.insets.horizontal.copyWith(bottom: Space.s24),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SButton(
          icon: Icons.play_arrow_rounded,
          label: preparing
              ? 'Getting ready'
              : 'Continue ${place.session!.item.label} from ${place.name}',
          onPressed: preparing
              ? null
              : () => ref
                    .read(moveProvider.notifier)
                    .bringHere(place.id, place.session!),
        ),
      ),
    );
  }
}
