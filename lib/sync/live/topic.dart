import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'peer_topics.dart';

final _log = Logger('sentorr.sync.live');

/// Something one device owns and the others follow while linked. Declare
/// one per topic, shared by its publisher and followers.
class LiveTopic<T extends Object> {
  LiveTopic(
    this.name, {
    required this.encode,
    required this.decode,
    this.interval = const Duration(milliseconds: 100),
  });

  final String name;

  /// Only changed top-level keys are sent, so what changes often belongs in
  /// a key of its own. A null value is the same as no key. A list returned
  /// again is taken to be unchanged, so never change one.
  final Map<String, dynamic> Function(T value) encode;

  /// Null, or throwing, when it cannot be read.
  final T? Function(Map<String, dynamic> json) decode;

  /// The least time between two changes sent.
  final Duration interval;

  /// The topic on a device, by its id. Null when that device has nothing,
  /// is out of reach or sent something unreadable.
  late final from = Provider.autoDispose.family<T?, String>((ref, deviceId) {
    final json = ref.watch(
      peerTopicsProvider.select((devices) => devices[deviceId]?[name]),
    );
    if (json == null) return null;
    try {
      final value = decode(json);
      if (value == null) _log.info('Unreadable $name from $deviceId');
      return value;
    } catch (error) {
      _log.info('Unreadable $name from $deviceId: $error');
      return null;
    }
  });
}
