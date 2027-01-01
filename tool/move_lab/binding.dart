import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Without announcing the lab to the network. The two processes are told of
/// each other, and macOS holds an app's main thread there until someone has
/// answered whether it may use the local network.
class LabBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() =>
      _Quiet(super.createBinaryMessenger());
}

class _Quiet implements BinaryMessenger {
  _Quiet(this._all);
  final BinaryMessenger _all;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) =>
      channel.startsWith('fr.skyost.bonsoir')
      ? Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null))
      : _all.send(channel, message);

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _all.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async => ui.channelBuffers.push(channel, data, callback ?? (_) {});
}
