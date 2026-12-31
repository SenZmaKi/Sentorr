import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/errors/error_reports.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/pairing.dart';
import 'package:sentorr/sync/service.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/error_toasts.dart';
import 'package:sentorr/ui/components/github_star_prompt.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/settings/folder_accepted.dart';
import 'package:sentorr/ui/pages/settings/sections/pairing_sheet.dart';

import '../support/fake_sync.dart';
import '../support/tv.dart';

/// As on a TV, with no app to choose folders with.
class _NoPicker extends FilePicker {
  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => throw PlatformException(code: 'no_activity');
}

class _Pairing extends PairingNotifier {
  final decided = <bool>[];

  @override
  PairingState build() => PairingOpen(DateTime(2100));

  @override
  void open() {}

  @override
  void close() {}

  @override
  Future<void> decide(bool match) async => decided.add(match);

  void show(PairingState next) => state = next;
}

class _Nearby extends NearbyDevicesNotifier {
  @override
  Map<String, NearbyDevice> build() => const {};

  void show(List<NearbyDevice> all) => state = {for (final d in all) d.id: d};
}

NearbyDevice _device(String id, {bool pairing = false}) => NearbyDevice(
  id: id,
  name: 'Device $id',
  address: (host: '192.168.1.2', port: 1),
  pairing: pairing,
);

void main() {
  setUp(loadTvFonts);

  testWidgets('pairing starts each step on what comes next', (tester) async {
    final container = ProviderContainer(
      overrides: [
        ...syncOverrides(),
        pairingProvider.overrideWith(_Pairing.new),
        nearbyDevicesProvider.overrideWith(_Nearby.new),
      ],
    );
    addTearDown(container.dispose);
    final nearby = container.read(nearbyDevicesProvider.notifier) as _Nearby;
    await pumpTv(
      tester,
      Center(
        child: InitialFocus(
          child: Consumer(
            builder: (context, ref, _) => SButton(
              label: 'Pair',
              onPressed: () => showPairingSheet(context, ref),
            ),
          ),
        ),
      ),
      container: container,
    );
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Address of the device to pair with');
    nearby.show([_device('a'), _device('b')]);
    await settleTv(tester);
    expect(focusedLabel(), 'Device a');
    await expectRemoteReachesAll(tester);
    while (focusedLabel() != 'Device b') {
      await press(tester, Remote.up);
      if (focusedLabel() == 'Device a') await press(tester, Remote.down);
    }
    // One found later goes above it, and another leaves.
    nearby.show([_device('c', pairing: true), _device('b')]);
    await settleTv(tester);
    expect(focusedLabel(), 'Device b');

    final pairing = container.read(pairingProvider.notifier) as _Pairing;
    pairing.show(const PairingConnecting('Device b'));
    await settleTv(tester);
    expect(focusedLabel(), 'Cancel');
    pairing.show(const PairingCompare('123456', 'Device b'));
    await settleTv(tester);
    expect(focusedLabel(), "Doesn't match");
    await press(tester, Remote.right);
    await press(tester, Remote.select);
    expect(pairing.decided, [true]);
    pairing.show(const PairingFailed('No answer'));
    await settleTv(tester);
    expect(focusedLabel(), 'Try again');
    pairing.show(const PairingDone('Device b'));
    await settleTv(tester);
    expect(focusedLabel(), 'Done');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Pair');
  });

  testWidgets('an error is only read, and leaves focus alone', (tester) async {
    await pumpTv(
      tester,
      ErrorToasts(
        child: Center(
          child: InitialFocus(
            child: SButton(label: 'Page', onPressed: () {}),
          ),
        ),
      ),
    );
    ErrorReports.report('Playback failed', 'No signal');
    await settleTv(tester);
    expect(find.text('Playback failed'), findsOneWidget);
    expect(find.text('Copy details'), findsNothing);
    expect(find.byTooltip('Dismiss'), findsNothing);
    for (final direction in Remote.directions) {
      await press(tester, direction);
      expect(focusedLabel(), 'Page');
    }
    await tester.pump(ErrorToasts.remoteLifetime);
    expect(find.text('Playback failed'), findsNothing);
  });

  testWidgets('without a folder picker the viewer is told', (tester) async {
    FilePicker.platform = _NoPicker();
    final reports = <ErrorReport>[];
    final heard = ErrorReports.stream.listen(reports.add);
    addTearDown(heard.cancel);
    expect(await chooseFolder('Choose'), isNull);
    await tester.pump();
    expect(reports.single.title, "Can't choose a folder here");
  });

  testWidgets('without a browser the star prompt shows the address', (
    tester,
  ) async {
    await pumpTv(
      tester,
      Center(
        child: Builder(
          builder: (context) => InitialFocus(
            child: SButton(
              label: 'Ask',
              onPressed: () => showGithubStarPrompt(context),
            ),
          ),
        ),
      ),
    );
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Not now');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Star on GitHub');
    await press(tester, Remote.select);
    // The platform answers outside the test's own time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await settleTv(tester);
    expect(find.textContaining('github.com/SenZmaKi/Sentorr'), findsOneWidget);
    expectFocusVisible();
  });
}
