import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/move/place_state.dart';
import '../../../sync/places.dart';
import '../../../sync/session/shared_session.dart';
import '../../pages/settings/sections/pairing_sheet.dart';
import '../../shared/theme/theme.dart';
import '../adaptive_sheet.dart';
import '../device_icon.dart';
import '../remote/remote.dart';
import 'place_row.dart';

export '../../../sync/move/place_state.dart';

/// Asks where something should play. Choosing closes it and calls [onChoose]
/// at once, also for the current place, which takes back an earlier choice.
///
/// [onOpened] is the moment to prepare likely places. [onClosed] follows
/// [onChoose] and gets the same place, or null when nothing was chosen.
Future<void> showDevicePicker(
  BuildContext context, {
  required ValueListenable<PlaceState> state,
  required ValueChanged<PlaybackPlace> onChoose,
  VoidCallback? onOpened,
  ValueChanged<PlaybackPlace?>? onClosed,
}) async {
  onOpened?.call();
  final chosen = await showAdaptiveSheet<PlaybackPlace>(
    context,
    maxWidth: 400,
    builder: (_) => DevicePicker(state: state),
  );
  if (chosen != null) onChoose(chosen);
  onClosed?.call(chosen);
}

/// The picker's content; it pops its route with the chosen [PlaybackPlace].
class DevicePicker extends ConsumerStatefulWidget {
  const DevicePicker({super.key, required this.state});

  final ValueListenable<PlaceState> state;

  @override
  ConsumerState<DevicePicker> createState() => _DevicePickerState();
}

class _DevicePickerState extends ConsumerState<DevicePicker> {
  /// Every place listed since it opened, in that order: one unpaired
  /// meanwhile stays, or the rows beneath would move under a finger.
  final _listed = <String, PlaybackPlace>{};

  /// The row that starts with focus, settled as it opens.
  String? _first;
  static const _pair = 'pair';

  bool _chosen = false;

  void _choose(PlaybackPlace place) {
    // The rows still take taps while the sheet leaves.
    if (_chosen) return;
    _chosen = true;
    Navigator.pop(context, place);
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(playbackPlacesProvider);
    for (final place in places) {
      _listed[place.id] = place;
    }
    final paired = {for (final place in places) place.id};
    final alone = places.length == 1;
    return ValueListenableBuilder(
      valueListenable: widget.state,
      builder: (context, state, _) {
        _first ??= alone ? _pair : _start(places, state).id;
        return FocusScroll(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // A remote's focus ring reaches past its row.
            spacing: Space.s4,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s8),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Play on',
                    style: context.type.subtitle.copyWith(
                      color: context.colors.foreground,
                    ),
                  ),
                ),
              ),
              for (final place in _listed.values)
                _row(place, state, paired: paired.contains(place.id)),
              if (alone)
                PlaceRow(
                  key: const ValueKey(_pair),
                  icon: Icons.add_link_rounded,
                  name: 'Pair a device',
                  detail: 'Play on your TV, phone or computer',
                  first: _first == _pair,
                  // Over this one, which then lists the new device.
                  onTap: () => showPairingSheet(context, ref),
                ),
            ],
          ),
        );
      },
    );
  }

  PlaybackPlace _start(List<PlaybackPlace> places, PlaceState state) =>
      places.where((p) => p.choosable && state.isCurrent(p)).firstOrNull ??
      places.first;

  Widget _row(PlaybackPlace place, PlaceState state, {required bool paired}) {
    final c = context.colors;
    final current = state.isCurrent(place);
    final failure = state.failure?.placeId == place.id ? state.failure : null;
    final preparing = state.preparing == place.id;
    final choosable = paired && place.choosable;
    return PlaceRow(
      key: ValueKey(place.id),
      icon: deviceIcon(place.kind),
      name: place.name,
      detail: !paired
          ? 'No longer paired'
          : failure?.reason ??
                (!place.inReach
                    ? 'Asleep'
                    : !place.canPlay
                    ? "Can't play video"
                    : preparing
                    ? 'Getting ready'
                    : place.isHere
                    ? 'This device'
                    : _playing(place)),
      announce: failure != null,
      selected: current,
      first: _first == place.id,
      mark: current
          ? Icon(
              Icons.check_rounded,
              size: IconSizes.control,
              color: c.foreground,
            )
          : failure != null
          ? Icon(
              Icons.error_outline_rounded,
              size: IconSizes.control,
              color: c.error,
            )
          : preparing && choosable
          ? Icon(
              Icons.more_horiz_rounded,
              size: IconSizes.control,
              color: c.foregroundSecondary,
            )
          : null,
      onTap: choosable ? () => _choose(place) : null,
    );
  }

  static String? _playing(PlaybackPlace place) {
    final session = place.session;
    if (session == null) return null;
    final name = (session.item.series ?? session.item.title).title;
    return switch (session.status) {
      SessionStatus.ended || SessionStatus.failed => null,
      _ => session.wanted ? 'Playing $name' : '$name, paused',
    };
  }
}
