import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/stream/session_config.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/focus_targets.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/settings/settings_category.dart';
import 'package:sentorr/ui/pages/settings/settings_page.dart';
import 'package:sentorr/ui/pages/settings/settings_panes.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:sentorr/updates/controller.dart';
import 'package:sentorr/updates/models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';
import '../support/tv.dart';

class _Source extends FakeTorrentSource {
  _Source(this.id) : super((_) async => []);
  @override
  final TorrentSourceId id;
}

class _Updates extends UpdateController {
  _Updates(this.shown);
  final UpdateState shown;

  @override
  UpdateState build() => shown;
}

/// Saves in memory: real file IO never completes in a widget test.
class _MemorySettings extends SettingsRepository {
  _MemorySettings() : super(JsonFileStore(File('unused')));

  @override
  Future<void> save(AppSettings settings) async {}
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
  SettingsCategory? open,
  bool shell = false,
  UpdateState? update,
}) async {
  await loadTvFonts();
  final network = NetworkClient(http2: false, logging: false);
  addTearDown(network.close);
  final container = ProviderContainer(
    overrides: [
      networkClientProvider.overrideWithValue(network),
      initialSettingsProvider.overrideWithValue(settings),
      settingsRepositoryProvider.overrideWithValue(_MemorySettings()),
      torrentDirectoryProvider.overrideWithValue('/torrents'),
      downloadsDirectoryProvider.overrideWithValue('/downloads'),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides([]),
      ...watchHistoryOverrides(),
      if (update != null) updatesProvider.overrideWith(() => _Updates(update)),
      torrentRepositoryProvider.overrideWithValue(
        TorrentRepository([
          for (final id in TorrentSourceId.values) _Source(id),
        ]),
      ),
    ],
  );
  addTearDown(container.dispose);
  if (open != null) {
    container.read(settingsRequestProvider.notifier).open(open);
  }
  await pumpTv(
    tester,
    shell
        ? AppShell(
            pages: {
              for (final d in AppDestination.values)
                d: d == AppDestination.settings
                    ? const SettingsPage()
                    : InitialFocus(
                        child: SButton(label: 'On ${d.name}', onPressed: () {}),
                      ),
            },
            titlePage: (TitleRoute _) => const SizedBox(),
            personPage: (_) => const SizedBox(),
          )
        // The room the rail leaves.
        : Align(
            alignment: Alignment.centerRight,
            child: SizedBox(width: 824, child: const SettingsPage()),
          ),
    container: container,
    page: !shell,
  );
  return container;
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settleTv(tester);
}

bool _inContent() =>
    layoutRect(FocusManager.instance.primaryFocus!.context!).left > 300;

/// Moves [way] until [label] has focus.
Future<void> _to(WidgetTester tester, Object label, [dynamic way]) async {
  for (var i = 0; i < 40; i++) {
    if (wrapMatcher(label).matches(focusedLabel(), {})) return;
    await press(tester, way ?? Remote.down);
  }
  fail('never came to $label, at ${focusedLabel()}');
}

void main() {
  testWidgets('moving along the categories shows each', (tester) async {
    await _pump(tester);
    SettingsCategory shown() =>
        tester.widget<SettingsPanes>(find.byType(SettingsPanes)).active!;
    while (shown() != SettingsCategory.values.first) {
      final before = shown();
      await press(tester, Remote.up);
      expect(shown(), isNot(before));
    }
    for (final category in SettingsCategory.values) {
      expect(shown(), category);
      // Still among the categories.
      expect(focusedLabel(), category.title);
      expectFocusVisible();
      if (category != SettingsCategory.values.last) {
        await press(tester, Remote.down);
      }
    }
    await press(tester, Remote.up, times: SettingsCategory.values.length);
    expect(focusedLabel(), 'Search settings');
    // Which gives way to the category last shown.
    await press(tester, Remote.down);
    expect(focusedLabel(), SettingsCategory.values.first.title);
  });

  testWidgets('an icon button names itself while focused', (tester) async {
    await pumpTv(
      tester,
      Center(
        child: InitialFocus(
          child: SIconButton(
            icon: Icons.done_all_rounded,
            tooltip: 'Mark season watched',
            onPressed: () {},
          ),
        ),
      ),
    );
    await settleTv(tester);
    expect(find.text('Mark season watched'), findsOneWidget);
  });

  testWidgets('choosing a category goes to its settings, Back returns', (
    tester,
  ) async {
    await _pump(tester);
    expect(focusedLabel(), 'Finding torrents');
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Streaming');
    await press(tester, Remote.select);
    expect(_inContent(), isTrue);
    expectFocusVisible();
    await press(tester, Remote.down, times: 3);
    await _back(tester);
    expect(focusedLabel(), 'Streaming');
    await press(tester, Remote.right);
    expect(_inContent(), isTrue);
    for (var i = 0; _inContent() && i < 4; i++) {
      await press(tester, Remote.left);
    }
    expect(focusedLabel(), 'Streaming');
  });

  testWidgets('Back leaves settings only from the categories', (tester) async {
    final container = await _pump(tester, shell: true);
    container.read(appDestinationProvider.notifier).go(AppDestination.settings);
    await settleTv(tester);
    expect(focusedLabel(), 'Finding torrents');
    await press(tester, Remote.select);
    expect(_inContent(), isTrue);
    await _back(tester);
    expect(container.read(appDestinationProvider), AppDestination.settings);
    expect(focusedLabel(), 'Finding torrents');
    await _back(tester);
    expect(container.read(appDestinationProvider), AppDestination.home);
    expect(focusedLabel(), 'On home');
  });

  testWidgets('the update in the rail goes on to its settings', (tester) async {
    final container = await _pump(
      tester,
      shell: true,
      update: const UpdateState(phase: UpdatePhase.failed),
    );
    await press(tester, Remote.left);
    await _to(tester, startsWith('Update'));
    await press(tester, Remote.select);
    expect(container.read(appDestinationProvider), AppDestination.settings);
    expect(_inContent(), isTrue);
    await _back(tester);
    expect(focusedLabel(), 'Updates & about');
  });

  testWidgets('a link to a category lands on its settings each time', (
    tester,
  ) async {
    final container = await _pump(tester, open: SettingsCategory.updates);
    expect(_inContent(), isTrue);
    await _back(tester);
    expect(focusedLabel(), 'Updates & about');
    container
        .read(settingsRequestProvider.notifier)
        .open(SettingsCategory.downloads);
    await settleTv(tester);
    expect(_inContent(), isTrue);
    await _back(tester);
    expect(focusedLabel(), 'Downloads');
  });

  testWidgets('search shows results in reach, and Back ends it', (
    tester,
  ) async {
    await _pump(tester);
    await _to(tester, 'Search settings', Remote.up);
    await press(tester, Remote.select);
    await tester.enterText(find.byType(EditableText).first, 'countdown');
    await settleTv(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTv(tester);
    for (var i = 0; !_inContent() && i < 4; i++) {
      await press(tester, Remote.right);
    }
    expect(_inContent(), isTrue);
    expect(find.bySemanticsLabel(RegExp('^Open ')), findsWidgets);
    expectFocusVisible();
    await press(tester, Remote.down);
    expect(_inContent(), isTrue);
    await _back(tester);
    expect(find.text('countdown'), findsNothing);
    expect(focusedLabel(), 'Finding torrents');
  });

  testWidgets('a custom value keeps focus as its field comes and goes', (
    tester,
  ) async {
    await _pump(tester, open: SettingsCategory.network);
    final field = find.byType(SettingsPanes);
    expect(field, findsOneWidget);
    await _to(tester, contains('ownload limit'));
    final row = layoutRect(FocusManager.instance.primaryFocus!.context!);
    await press(tester, Remote.select);
    await _to(tester, 'Custom');
    await press(tester, Remote.select);
    expectFocusVisible();
    expect(
      layoutRect(FocusManager.instance.primaryFocus!.context!).top,
      closeTo(row.top, 60),
    );
  });

  testWidgets('a source moved up or down keeps focus on its button', (
    tester,
  ) async {
    await _pump(tester, open: SettingsCategory.streaming);
    final button = find.byTooltip('Move Episode audio up');
    Focus.of(
      tester.element(find.descendant(of: button, matching: find.byType(Icon))),
    ).requestFocus();
    await settleTv(tester);
    await press(tester, Remote.select);
    expect(find.text('1. Episode audio'), findsOneWidget);
    expect(focusedLabel(), 'Move Episode audio up');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Move Episode audio down');
  });

  testWidgets('folders have nothing to open them with', (tester) async {
    await _pump(tester, open: SettingsCategory.downloads);
    expect(find.text('Open'), findsNothing);
    expect(find.text('Change'), findsOneWidget);
  });

  for (final category in SettingsCategory.values) {
    testWidgets('everything in ${category.title} is in reach', (tester) async {
      await _pump(tester, open: category);
      // Up and Down among the categories would show another; a test above
      // goes along them.
      final others = {
        for (final c in SettingsCategory.values)
          if (c != category) c.title,
      };
      await expectRemoteReachesAll(
        tester,
        ignoring: (name) => others.contains(name) || name == 'Search settings',
        skipping: (name, direction) =>
            name == 'Search settings' ||
            (name == category.title &&
                (direction == Remote.up || direction == Remote.down)),
      );
    });
  }
}
