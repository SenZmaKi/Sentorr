import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/media_session/android.dart';
import 'package:sentorr/player/media_session/media_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('sentorr/media_session');
  final calls = <MethodCall>[];
  late AndroidMediaSession session;

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    session = AndroidMediaSession();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> receive(String method, [Object? arguments]) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );

  MediaSessionState state({Uint8List? artwork}) => MediaSessionState(
    title: 'Film',
    status: MediaSessionStatus.playing,
    position: const Duration(minutes: 1),
    artwork: artwork,
    device: const MediaSessionDevice(name: 'TV', volume: 40),
  );

  test('a new session after a dismissal gets its artwork again', () async {
    final artwork = Uint8List.fromList([1]);
    await session.update(state(artwork: artwork));
    await session.update(state(artwork: artwork));
    await receive('dismissed');
    expect(session.active, isFalse);
    await session.update(state(artwork: artwork));

    expect(calls.map((c) => (c.arguments as Map).containsKey('artwork')), [
      true,
      false,
      true,
    ]);
  });

  test('lock screen seeks and volume presses arrive in their units', () async {
    final actions = <MediaSessionAction>[];
    session.actions.listen(actions.add);
    await receive('seek', 90000);
    await receive('volume', 45);
    await receive('made-up');
    await pumpEventQueue();

    expect(actions, hasLength(2));
    expect(
      (actions[0] as MediaSessionSeek).position,
      const Duration(seconds: 90),
    );
    expect((actions[1] as MediaSessionVolume).level, 45);
  });

  test('a refused service is reported and playback calls still work', () async {
    final background = <bool>[];
    session.background.listen(background.add);
    messenger.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'update_failed'),
    );
    await session.update(state());
    await receive('background', {'held': false, 'reason': 'not allowed'});
    await pumpEventQueue();

    expect(background, [false]);
  });
}
