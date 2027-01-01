import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../player/linked/linked_player.dart';
import '../../../player/queue_builder.dart';
import '../../../settings/notifier.dart';
import '../../../sync/move/play_on.dart';
import '../../../sync/places.dart';
import '../../../titles/pick_up.dart';
import '../../../watching/notifier.dart';
import '../../components/devices/device_button.dart';
import '../../components/devices/move_button.dart';
import '../../components/pick_up_button.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';

/// Play, and beside it where to play: this device or another. Once the title
/// plays, that moves it instead.
class PlayAction extends ConsumerWidget {
  const PlayAction({super.key, required this.title, required this.onCaughtUp});

  final ImdbTitle title;
  final VoidCallback onCaughtUp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final button = PickUpButton(
      titleId: title.id,
      onCaughtUp: onCaughtUp,
      onPressed: () => ref.playOrPickUp(title),
    );
    final playing =
        ref.watch(
          nowPlayingProvider.select((item) => isPlaying(item, title.id)),
        ) ||
        ref.watch(
          linkedPlaybackProvider.select(
            (l) => isPlaying(l?.session.item, title.id),
          ),
        );
    const padding = EdgeInsets.only(left: Space.s8);
    final where = playing
        ? const MoveButton(padding: padding)
        : ref.watch(
            pickUpPresentationProvider(title.id)
                .select((pick) => pick?.caughtUp == true),
          )
        ? const SizedBox.shrink()
        : DeviceButton(
            state: ref.watch(playOnProvider),
            padding: padding,
            onChoose: (place) => place.isHere
                ? unawaited(ref.playOrPickUp(title))
                : unawaited(_playOn(ref, place)),
          );
    return LayoutBuilder(
      // Where the button should fill the width, it still does.
      builder: (context, box) => Row(
        mainAxisSize: box.hasTightWidth ? MainAxisSize.max : MainAxisSize.min,
        children: [
          box.hasTightWidth ? Expanded(child: button) : Flexible(child: button),
          where,
        ],
      ),
    );
  }

  /// From where the viewer left off here, which that device may not know yet.
  Future<void> _playOn(WidgetRef ref, PlaybackPlace place) async {
    // The page may be gone by the time the next episode is known.
    final container = ProviderScope.containerOf(ref.context, listen: false);
    PickUp? pick;
    try {
      pick = await container.read(pickUpProvider(title.id).future);
    } on Object {
      // Starting a series over would lose the viewer's place there too.
      return container.read(playOnProvider.notifier).unknown(place);
    }
    final item = pick?.item;
    await container
        .read(playOnProvider.notifier)
        .start(
          place,
          item == null ? PlayTitle(title) : requestFor(item),
          at: item == null
              ? null
              : container
                    .read(watchHistoryProvider.notifier)
                    .resumePoint(
                      item.id,
                      settings: container.read(settingsProvider).streaming,
                    ),
        );
  }
}
