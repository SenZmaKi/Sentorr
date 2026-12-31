import 'package:flutter/widgets.dart';

import 'player_remote.dart';
import 'remote_focus.dart';

/// Something offered over the picture for a while, e.g. to skip an intro.
abstract interface class RemoteOffer {
  bool get hasFocus;

  /// Whether another control of the offer lies that way from the focused one.
  bool leadsOn(int direction);

  /// Back was pressed on it.
  void decline();
}

/// Hands the player's [PlayerRemote] to what is in it; there is none unless
/// a remote is what drives the app.
class PlayerRemoteScope extends InheritedWidget {
  const PlayerRemoteScope({
    super.key,
    required this.remote,
    required super.child,
  });

  final PlayerRemote? remote;

  static PlayerRemote? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerRemoteScope>()?.remote;

  @override
  bool updateShouldNotify(PlayerRemoteScope old) => old.remote != remote;
}

/// Marks the control that is [spot], for the remote to find.
class RemoteAnchor extends StatelessWidget {
  const RemoteAnchor(this.spot, {super.key, required this.child});

  final RemoteSpot spot;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      switch (PlayerRemoteScope.maybeOf(context)) {
        final remote? => Focus(
          focusNode: remote.focus.spots[spot],
          includeSemantics: false,
          child: child,
        ),
        null => child,
      };
}
