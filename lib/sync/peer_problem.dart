import 'dart:async';

import 'peer_request.dart';

/// Why syncing with a paired device failed, in words for the viewer; the
/// log has the details.
String peerProblem(Object error) => switch (error) {
  PeerException(status: 403) =>
    'It is no longer paired with this device. Unpair it here, then pair '
        'again.',
  PeerException(:final message) => message,
  TimeoutException() => 'It took too long to answer.',
  FormatException() => 'It sent something this device could not read.',
  _ => 'Syncing did not work. It will be tried again.',
};
