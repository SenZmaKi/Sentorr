import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/focus_column.dart';
import 'package:sentorr/ui/components/inputs.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/select.dart';
import 'package:sentorr/ui/components/toggle.dart';
import 'package:sentorr/ui/pages/home/featured_hero.dart';
import 'package:sentorr/ui/pages/launch/launch_states.dart';
import 'package:sentorr/ui/pages/player/bar_visibility.dart';
import 'package:sentorr/ui/pages/player/menu_rows.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_input.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/seek_bar.dart';
import 'package:sentorr/ui/pages/torrent_picker/torrent_picker.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/screen_rotation.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  testWidgets('remote selects and scrolls to a focused action', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      AdaptiveScope(
        input: InputMode.remote,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 1100),
                  Interactive(
                    onTap: () => selected = true,
                    semanticLabel: 'Open title',
                    builder: (_, _) =>
                        const SizedBox(height: 60, child: Text('Open title')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Focus.of(tester.element(find.text('Open title'))).requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('Open title').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selected, isTrue);
  });

  testWidgets('remote seeks with the focused player bar', (tester) async {
    Duration? seek;
    await tester.pumpWidget(
      AdaptiveScope(
        input: InputMode.remote,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SeekBar(
                  position: const Duration(seconds: 30),
                  duration: const Duration(minutes: 2),
                  downloaded: const [],
                  onSeek: (value) => seek = value,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Focus.of(
      tester.element(
        find.descendant(
          of: find.byType(SeekBar),
          matching: find.byType(GestureDetector),
        ),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(seek, const Duration(seconds: 40));
  });

  testWidgets('remote moves between page content and left side nav', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: AdaptiveScope(
          input: InputMode.remote,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: AppShell(
              pages: {
                AppDestination.home: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 72, left: 32),
                    child: SButton.primary(
                      label: 'Play hero',
                      autofocus: true,
                      onPressed: () {},
                    ),
                  ),
                ),
                AppDestination.search: const Center(child: Text('Search page')),
                AppDestination.lists: const SizedBox.shrink(),
                AppDestination.downloads: const SizedBox.shrink(),
                AppDestination.settings: const SizedBox.shrink(),
              },
              titlePage: (_) => const SizedBox.shrink(),
              personPage: (_) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Pressing Left from the content area moves focus into SideNav.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('Search page'), findsOneWidget);
  });

  testWidgets(
    'remote navigates launch dialog actions when key listener wraps',
    (tester) async {
      var interrupted = false;
      var cancelled = false;
      var played = false;
      await tester.pumpWidget(
        AdaptiveScope(
          input: InputMode.remote,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: Center(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, _) {
                    interrupted = true;
                    return KeyEventResult.ignored;
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SButton.ghost(label: 'Show more', onPressed: () {}),
                      const SizedBox(height: 16),
                      LaunchActions(
                        onCancel: () => cancelled = true,
                        primary: SButton.primary(
                          label: 'Play',
                          autofocus: true,
                          onPressed: () => played = true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Left moves from Play to Cancel and triggers the outer key listener.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(interrupted, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(cancelled, isTrue);
      expect(played, isFalse);
    },
  );

  testWidgets('remote navigates past STextField and types with TV keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fieldFocus = FocusNode();
    final controller = TextEditingController();
    addTearDown(fieldFocus.dispose);
    addTearDown(controller.dispose);
    var nextPressed = false;
    String? submitted;

    await tester.pumpWidget(
      AdaptiveScope(
        input: InputMode.remote,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: Column(
              children: [
                STextField(
                  controller: controller,
                  focusNode: fieldFocus,
                  hint: 'Search',
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) => submitted = value,
                ),
                const SizedBox(height: 16),
                SButton.primary(
                  label: 'Next item',
                  onPressed: () => nextPressed = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    fieldFocus.requestFocus();
    await tester.pump();
    // Without pressing Select, TextField stays read-only and D-pad moves past.
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(nextPressed, isTrue);

    // Move back up and press Select to open the built-in TV keyboard.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    // First key ('q') is autofocused; Select types 'q', Right+Select types 'w'.
    expect(find.text('q'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.text('qw|'), findsOneWidget);

    // Submit with Search button and verify focus returns to STextField.
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(controller.text, 'qw');
    expect(submitted, 'qw');
    expect(fieldFocus.hasFocus, isTrue);
  });

  testWidgets(
    'remote navigates across all player bars and open menus at 962x541',
    (tester) async {
      tester.view.physicalSize = const Size(962, 541);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final playerFocus = FocusNode(debugLabel: 'Player');
      final ui = PlayerUi();
      addTearDown(playerFocus.dispose);
      addTearDown(ui.dispose);

      // PlayerShortcuts only calls ui.wake() during arrow traversal.
      final actions = _StubPlayerActions(ui);
      var closed = false;
      var toggledPlay = false;
      var openedSettings = false;
      var chosenDecoder = false;

      await tester.pumpWidget(
        AdaptiveScope(
          input: InputMode.remote,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: PlayerUiScope(
                ui: ui,
                child: ListenableBuilder(
                  listenable: ui,
                  builder: (context, _) => PlayerShortcuts(
                    actions: actions,
                    focusNode: playerFocus,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned(
                          left: 16,
                          right: 16,
                          top: 16,
                          child: BarVisibility(
                            visible: ui.controlsVisible,
                            duration: Duration.zero,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SIconButton(
                                  icon: Icons.keyboard_arrow_down_rounded,
                                  tooltip: 'Minimize',
                                  onPressed: () {},
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text('Movie · 2026'),
                                      Interactive(
                                        onTap: () {},
                                        semanticLabel: 'Avengers: Doomsday',
                                        builder: (_, _) =>
                                            const Text('Avengers: Doomsday'),
                                      ),
                                    ],
                                  ),
                                ),
                                SIconButton(
                                  icon: Icons.download_rounded,
                                  tooltip: 'Download',
                                  onPressed: () {},
                                ),
                                const SizedBox(width: 8),
                                SIconButton(
                                  icon: Icons.close_rounded,
                                  tooltip: 'Close',
                                  onPressed: () => closed = true,
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 8,
                          child: BarVisibility(
                            visible: ui.controlsVisible,
                            duration: Duration.zero,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SeekBar(
                                  position: const Duration(seconds: 30),
                                  duration: const Duration(minutes: 120),
                                  downloaded: const [],
                                  onSeek: (_) {},
                                ),
                                Row(
                                  children: [
                                    SIconButton(
                                      icon: Icons.play_arrow_rounded,
                                      tooltip: 'Play',
                                      onPressed: () => toggledPlay = true,
                                    ),
                                    const Spacer(),
                                    SIconButton(
                                      icon: Icons.settings_outlined,
                                      tooltip: 'Settings',
                                      onPressed: () {
                                        openedSettings = true;
                                        ui.toggle(PlayerPanel.settings);
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (ui.panel == PlayerPanel.settings)
                          Positioned(
                            right: 16,
                            bottom: 80,
                            width: 300,
                            child: PlayerMenuSurface(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PlayerMenuRow(
                                    label: 'Video decoder',
                                    onTap: () => chosenDecoder = true,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 1. First arrow steps from PlayerShortcuts onto Minimize.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      // 2. Right -> Title -> Right -> Download -> Right -> Close (top-right!).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(closed, isTrue);

      // 3. Down from Close -> SeekBar -> Down -> Settings (bottom-right),
      //    Left -> Play (bottom-left).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(toggledPlay, isTrue);

      // 4. Right -> Settings -> Select opens PlayerMenuSurface and auto-focuses it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(openedSettings, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(chosenDecoder, isTrue);

      // 5. Close menu, let controls auto-hide while playing, then press an
      //    arrow: focus resumes on Settings (last focused button), not Minimize!
      ui.playing = true;
      ui.closePanel();
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(ui.controlsVisible, isFalse);

      openedSettings = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      expect(ui.controlsVisible, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(openedSettings, isTrue);
    },
  );

  testWidgets(
    'remote navigates between FeaturedHero card (Details) and Play/Resume',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var played = false;
      var openedDetails = false;
      var rotationSupported = true;

      await tester.pumpWidget(
        AdaptiveScope(
          input: InputMode.remote,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  rotationSupported = ScreenRotation.supported(context);
                  return FeaturedHero(
                    title: 'Avengers: Doomsday',
                    facts: const [],
                    synopsis: 'Synopsis',
                    artwork: const ColoredBox(color: Colors.black),
                    playLabel: 'Resume',
                    onPlay: () => played = true,
                    onDetails: () => openedDetails = true,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(rotationSupported, isFalse);

      // Focus Resume, then press Up to move onto the main hero card itself!
      Focus.of(tester.element(find.text('Resume'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      expect(openedDetails, isTrue);
      expect(played, isFalse);

      // Press Down from the hero card back to Resume and press Select to play!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      expect(played, isTrue);
    },
  );

  testWidgets(
    'remote navigates SSelect dropdown options without closing early',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var selected = 'Auto';
      await tester.pumpWidget(
        AdaptiveScope(
          input: InputMode.remote,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: Center(
                child: StatefulBuilder(
                  builder: (context, setState) => SSelect<String>(
                    options: const ['Auto', 'MediaCodec embed', 'Software'],
                    selected: {selected},
                    labelOf: (v) => v,
                    semanticLabel: 'Video decoder',
                    onSelected: (v) => setState(() => selected = v),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      Focus.of(tester.element(find.text('Auto'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      // Dropdown stays open while navigating options with D-pad Down!
      expect(find.text('MediaCodec embed'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('MediaCodec embed'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(selected, 'MediaCodec embed');
    },
  );

  testWidgets(
    'remote jumps Right from TorrentPicker to Play and Left from Cancel back',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pickerKey = GlobalKey<TorrentPickerState>();
      final cancelFocus = FocusNode();
      final playFocus = FocusNode();
      addTearDown(cancelFocus.dispose);
      addTearDown(playFocus.dispose);

      TorrentCandidate candidate(int i) => TorrentCandidate(
        release: TorrentRelease(
          source: TorrentSourceId.pirateBay,
          name: 'Movie.2026.1080p.Release.$i',
          infoHash: i.toRadixString(16).padLeft(40, '0'),
          magnet: Uri.parse(
            'magnet:?xt=urn:btih:${i.toRadixString(16).padLeft(40, '0')}',
          ),
          sizeBytes: 2 * 1024 * 1024 * 1024,
          seeders: 100 - i,
        ),
        score: 100 - i.toDouble(),
        qualityScore: 50,
        availabilityScore: 30,
        sizeScore: 20,
        requiresFileSelection: false,
      );

      final candidates = [for (var i = 0; i < 10; i++) candidate(i)];
      var played = false;

      await tester.pumpWidget(
        ProviderScope(
          child: AdaptiveScope(
            input: InputMode.remote,
            child: MaterialApp(
              theme: buildSentorrTheme(Brightness.dark),
              home: Scaffold(
                body: Column(
                  children: [
                    Expanded(
                      child: TorrentPicker(
                        key: pickerKey,
                        candidates: candidates,
                        selected: candidates.first,
                        onSelected: (_) {},
                        onJumpToActions: playFocus.requestFocus,
                      ),
                    ),
                    LaunchActions(
                      onCancel: () {},
                      cancelFocusNode: cancelFocus,
                      primaryFocusNode: playFocus,
                      onCancelLeft: () =>
                          pickerKey.currentState?.focusVisibleTorrent(),
                      primary: SButton.primary(
                        label: 'Play',
                        focusNode: playFocus,
                        onPressed: () => played = true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Focus the second torrent row, then press Right to jump straight to Play.
      Focus.of(tester.element(find.text('Movie.2026.1080p.Release.1')))
          .requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(playFocus.hasFocus, isTrue);

      // Left moves to Cancel; Left again jumps back to the second torrent row!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(cancelFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(cancelFocus.hasFocus, isFalse);

      // Right again -> Play -> Select plays!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      expect(played, isTrue);
    },
  );

  test('VideoAspectMode cycles Original, Zoom, and Fit to screen', () {
    final ui = PlayerUi();
    addTearDown(ui.dispose);
    expect(ui.aspectMode, VideoAspectMode.original);
    expect(ui.aspectMode.boxFit, BoxFit.contain);
    expect(ui.cycleAspectMode(), VideoAspectMode.zoom);
    expect(ui.aspectMode.boxFit, BoxFit.cover);
    expect(ui.cycleAspectMode(), VideoAspectMode.stretch);
    expect(ui.aspectMode.boxFit, BoxFit.fill);
    expect(ui.cycleAspectMode(), VideoAspectMode.original);
  });

  testWidgets(
    'remote keeps Up/Down within each Settings column and matches Y on Left/Right',
    (tester) async {
      tester.view.physicalSize = const Size(962, 541);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final searchFocus = FocusNode(debugLabel: 'SearchSettings');
      final catTopFocus = FocusNode(debugLabel: 'FindingTorrents');
      final catMidFocus = FocusNode(debugLabel: 'SyncBackup');
      final catBotFocus = FocusNode(debugLabel: 'UpdatesAbout');

      final rightTopFocus = FocusNode(debugLabel: 'PirateBayToggle');
      final rightMidToggleFocus = FocusNode(debugLabel: 'SeasonPacksToggle');
      final leftAlignedBtnFocus = FocusNode(debugLabel: 'ResetButton');
      final segLeftFocus = FocusNode(debugLabel: 'ThemeSystem');
      final segRightFocus = FocusNode(debugLabel: 'ThemeDark');
      final rightBotFocus = FocusNode(debugLabel: 'BottomToggle');

      for (final n in [
        searchFocus,
        catTopFocus,
        catMidFocus,
        catBotFocus,
        rightTopFocus,
        rightMidToggleFocus,
        leftAlignedBtnFocus,
        segLeftFocus,
        segRightFocus,
        rightBotFocus,
      ]) {
        addTearDown(n.dispose);
      }

      Widget navItem(String label, FocusNode node) => Interactive(
        focusNode: node,
        onTap: () {},
        semanticLabel: label,
        builder: (_, _) => SizedBox(
          height: 36,
          child: Align(alignment: Alignment.centerLeft, child: Text(label)),
        ),
      );

      Widget toggleRow(String label, FocusNode node) => SizedBox(
        height: 48,
        child: Row(
          children: [
            Expanded(child: Text(label)),
            SToggle(
              value: true,
              focusNode: node,
              onChanged: (_) {},
              semanticLabel: label,
            ),
          ],
        ),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(appDestinationProvider.notifier)
          .go(AppDestination.settings);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: AdaptiveScope(
            input: InputMode.remote,
            child: MaterialApp(
              theme: buildSentorrTheme(Brightness.dark),
              home: AppShell(
                pages: {
                  AppDestination.home: const SizedBox.shrink(),
                  AppDestination.search: const SizedBox.shrink(),
                  AppDestination.lists: const SizedBox.shrink(),
                  AppDestination.downloads: const SizedBox.shrink(),
                  AppDestination.settings: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FocusColumn(
                          stackedRows: true,
                          child: SizedBox(
                            width: 200,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                STextField(
                                  focusNode: searchFocus,
                                  hint: 'Search settings',
                                ),
                                const SizedBox(height: 16),
                                navItem('Finding torrents', catTopFocus),
                                const SizedBox(height: 140),
                                navItem('Sync & backup', catMidFocus),
                                const SizedBox(height: 150),
                                navItem('Updates & about', catBotFocus),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: FocusColumn(
                            stackedRows: true,
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Tall non-focusable section header above the
                                  // first setting (lower than Col 1 & Col 2 tops).
                                  const SizedBox(
                                    height: 84,
                                    child: Text('Finding torrents header'),
                                  ),
                                  toggleRow('Pirate Bay', rightTopFocus),
                                  // Tall group header gap that previously made
                                  // Col 2 items closer in Y than the next row!
                                  const SizedBox(
                                    height: 92,
                                    child: Text('Prompt before choosing'),
                                  ),
                                  toggleRow(
                                    'Season packs',
                                    rightMidToggleFocus,
                                  ),
                                  const SizedBox(height: 24),
                                  // Left-aligned button directly below a
                                  // right-aligned toggle (zero X overlap).
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Interactive(
                                      focusNode: leftAlignedBtnFocus,
                                      onTap: () {},
                                      semanticLabel: 'Reset defaults',
                                      builder: (_, _) => const SizedBox(
                                        width: 120,
                                        height: 36,
                                        child: Text('Reset defaults'),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Interactive(
                                        focusNode: segLeftFocus,
                                        onTap: () {},
                                        semanticLabel: 'System',
                                        builder: (_, _) => const SizedBox(
                                          width: 72,
                                          height: 36,
                                          child: Text('System'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Interactive(
                                        focusNode: segRightFocus,
                                        onTap: () {},
                                        semanticLabel: 'Dark',
                                        builder: (_, _) => const SizedBox(
                                          width: 72,
                                          height: 36,
                                          child: Text('Dark'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 80),
                                  toggleRow('Auto countdown', rightBotFocus),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                },
                titlePage: (_) => const SizedBox.shrink(),
                personPage: (_) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Focus top item of Column 3: pressing Up stays on rightTopFocus
      //    (never jumps to Column 2 'Search settings' or Column 1 'Home').
      rightTopFocus.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(rightTopFocus.hasFocus, isTrue);

      // 2. Pressing Down in Column 3 steps through every row in Column 3
      //    (across tall headers and from right-aligned toggle to left-aligned
      //    button) without ever jumping into Column 2.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(rightMidToggleFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(leftAlignedBtnFocus.hasFocus, isTrue);

      // Down into the 2-button row picks 'System' (closest in X to left button),
      // Right moves within the row to 'Dark', Down reaches bottom toggle, and
      // another Down stays in Column 3!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(segLeftFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(segRightFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(rightBotFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(rightBotFocus.hasFocus, isTrue);

      // 3. From bottom of Column 3 (near bottom of screen), pressing Left jumps
      //    to the bottom item of Column 2 ('Updates & about'), NOT the top!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(catBotFocus.hasFocus, isTrue);

      // Pressing Down past bottom of Column 2 stays on 'Updates & about'.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(catBotFocus.hasFocus, isTrue);

      // 4. Move Up to middle of Column 2 ('Sync & backup'), press Right: lands
      //    on the middle-of-screen item in Column 3, NOT top or bottom!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(catMidFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(rightTopFocus.hasFocus, isFalse);
      expect(rightBotFocus.hasFocus, isFalse);

      // 5. Move back Left to Column 2, Up to top ('Search settings'), press Up
      //    (stays in Column 2), then Left to Column 1 ('Home' in SideNav), and
      //    press Up (stays on 'Home', never jumps back to Column 2!).
      catTopFocus.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(searchFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(searchFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      final homeElement = tester.element(find.text('Home'));
      expect(Focus.of(homeElement).hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(Focus.of(homeElement).hasFocus, isTrue);
    },
  );
}

class _StubPlayerActions implements PlayerActions {
  _StubPlayerActions(this.ui);

  @override
  final PlayerUi ui;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
