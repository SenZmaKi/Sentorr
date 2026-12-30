import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/pages/player/center_feedback.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/volume_control.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  testWidgets('dragging the volume shows its percentage under a hand cursor', (
    tester,
  ) async {
    final ui = PlayerUi();
    addTearDown(ui.dispose);
    final actions = _Actions(ui);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: PlayerUiScope(
          ui: ui,
          child: Stack(
            children: [
              const Positioned.fill(child: CenterFeedback()),
              Align(
                alignment: Alignment.bottomLeft,
                child: VolumeControl(
                  volume: 100,
                  actions: actions,
                  clock: const SizedBox.shrink(),
                  clockWidth: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(VolumeControl)));
    await tester.pumpAndSettle();
    final slider = find.bySemanticsLabel('Volume');
    await mouse.moveTo(tester.getCenter(slider));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );

    await mouse.down(tester.getCenter(slider));
    for (var i = 0; i < 30; i++) {
      await mouse.moveBy(const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('${actions.volume!.round()}%'), findsOneWidget);
    final fade = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(CenterFeedback),
        matching: find.byType(Opacity),
      ),
    );
    expect(fade.opacity, greaterThan(0.9));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('%'), findsNothing);
  });
}

class _Actions implements PlayerActions {
  _Actions(this.ui);

  @override
  final PlayerUi ui;

  double? volume;

  @override
  void setVolume(double volume, {bool acknowledge = false}) {
    this.volume = volume;
    if (acknowledge) {
      ui.flash(PlayerFeedback(volumeIcon(volume), label: '${volume.round()}%'));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
