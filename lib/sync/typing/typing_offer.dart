import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/android_tv.dart';
import '../commands/latest.dart';
import '../commands/sender.dart';
import '../devices.dart';
import '../live/peer_topics.dart';
import '../session/device_info.dart';
import 'shared_field.dart';

/// A field on another device that this one can type into.
class TypingOffer {
  const TypingOffer({
    required this.deviceId,
    required this.deviceName,
    required this.kind,
    required this.field,
  });

  final String deviceId, deviceName;
  final DeviceKind? kind;
  final SharedField field;
}

/// Null while no linked device has a field open, and on a television.
final typingOfferProvider = Provider.autoDispose<TypingOffer?>((ref) {
  if (isAndroidTv) return null;
  final id = ref.watch(
    peerTopicsProvider.select(
      (devices) => devices.entries
          .where((d) => d.value[sharedFieldTopic.name] != null)
          .firstOrNull
          ?.key,
    ),
  );
  final field = id == null ? null : ref.watch(sharedFieldTopic.from(id));
  if (id == null || field == null) return null;
  final info = ref.watch(deviceInfoTopic.from(id));
  return TypingOffer(
    deviceId: id,
    deviceName:
        info?.name ??
        ref.read(devicesProvider).byId(id)?.name ??
        'your other device',
    kind: info?.kind ?? ref.read(devicesProvider).byId(id)?.kind,
    field: field,
  );
});

/// Types into one field on another device.
class RemoteTyping {
  RemoteTyping(this._sender, this.offer)
    : _latest = LatestCommand(
        _sender,
        offer.deviceId,
        FieldCommand.type,
        expires: _expires,
        waits: true,
      );

  /// Long enough to outlast a link that has to be made again.
  static const _expires = Duration(seconds: 8);

  final CommandSender _sender;
  final TypingOffer offer;
  final LatestCommand _latest;
  int _onTheirWay = 0;

  /// Whether what the other device says may be older than what was typed.
  bool get isSettled => _onTheirWay == 0;

  Map<String, dynamic> _with(String text) => {
    'id': offer.field.id,
    'text': text,
  };

  Future<CommandResult> type(String text) => _count(_latest.send(_with(text)));

  Future<CommandResult> submit(String text) => _count(
    _sender.send(
      offer.deviceId,
      FieldCommand.submit,
      arguments: _with(text),
      expires: _expires,
      waits: true,
    ),
  );

  Future<CommandResult> _count(Future<CommandResult> sent) {
    _onTheirWay++;
    return sent.whenComplete(() => _onTheirWay--);
  }
}
