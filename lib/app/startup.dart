import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../settings/models.dart';
import '../shared/android_tv.dart';
import '../ui/components/app.dart';
import '../ui/components/launch_intro.dart';
import '../ui/shared/theme/theme.dart';
import '../ui/shared/window_manager.dart';
import 'bootstrap.dart';

/// Keeps startup failures visible and allows retry after failed resources unwind.
class AppStartup extends StatefulWidget {
  const AppStartup({
    super.key,
    this.initialize = AppRuntime.initialize,
    this.arguments = const [],
  });

  /// What the app was launched with.
  final List<String> arguments;
  final Future<AppRuntime> Function({
    ValueChanged<AppSettings>? onSettingsLoaded,
  })
  initialize;

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  AppRuntime? _runtime;
  Object? _error;
  bool _busy = true;
  bool _firstFrameDeferred = true;
  ThemeMode _themeMode = ThemeMode.system;

  /// Playing over the app as it loads; see [LaunchIntro].
  LaunchIntroArt? _intro;

  /// What the intro takes its picture of the app from.
  final _picture = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.deferFirstFrame();
    unawaited(_start());
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // Alongside the rest, which outlasts it, so nothing waits on it.
    final tv = settleAndroidTv();
    Future<void>? intro;
    try {
      final runtime = await widget.initialize(
        onSettingsLoaded: (settings) {
          if (!mounted) return;
          setState(() => _themeMode = settings.themeMode);
          if (settings.launchIntro) intro = _openWithIntro();
        },
      );
      await tv;
      await intro;
      if (!mounted) {
        await runtime.dispose();
        return;
      }
      setState(() {
        _runtime = runtime;
        _busy = false;
      });
      _allowFirstFrame();
      _revealAfterRendering(
        runtime.window,
        hidden: await runtime.startsInTray(widget.arguments),
      );
    } catch (error, stack) {
      Logger('sentorr.app').severe('Startup failed', error, stack);
      await tv;
      await intro;
      if (!mounted) return;
      setState(() {
        _error = error;
        _busy = false;
        _intro = null;
      });
      _allowFirstFrame();
      // Even failures before window initialization must be visible.
      _revealAfterRendering(WindowManager.getInstance());
    }
  }

  void _revealAfterRendering(WindowManager window, {bool hidden = false}) {
    if (!supportsWindowCustomization) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Every platform submits the app (or its startup error) as its first
      // frame. Desktop also waits for rasterization before showing its window.
      await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
      if (mounted) await window.reveal(hidden: hidden);
    });
  }

  /// On Android, starts the intro as soon as settings allow it, over the
  /// rest of startup. The first time only: not on Retry, and a running app
  /// that is opened again does not start up at all.
  Future<void> _openWithIntro() async {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    if (defaultTargetPlatform != TargetPlatform.android ||
        !_firstFrameDeferred ||
        dispatcher.accessibilityFeatures.disableAnimations) {
      return;
    }
    try {
      final art = await LaunchIntroArt.load(
        SentorrBrand.resolve(
          _themeMode,
          dispatcher.platformBrightness,
        ).brightness,
      );
      if (!mounted) return;
      setState(() => _intro = art);
      _allowFirstFrame();
    } catch (error, stack) {
      Logger('sentorr.app').info('Starting without the intro', error, stack);
    }
  }

  void _allowFirstFrame() {
    if (!_firstFrameDeferred) return;
    _firstFrameDeferred = false;
    WidgetsBinding.instance.allowFirstFrame();
  }

  @override
  void dispose() {
    _allowFirstFrame();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final intro = _intro;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _picture, child: _app()),
          if (intro != null)
            LaunchIntro(
              art: intro,
              app: _picture,
              ready: _runtime != null,
              onDone: () => setState(() => _intro = null),
            ),
        ],
      ),
    );
  }

  Widget _app() {
    final runtime = _runtime;
    if (runtime != null) {
      return UncontrolledProviderScope(
        container: runtime.container,
        child: const SentorrApp(),
      );
    }
    return MaterialApp(
      themeMode: _themeMode,
      themeAnimationDuration: Duration.zero,
      theme: buildSentorrTheme(Brightness.light),
      darkTheme: buildSentorrTheme(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: _busy
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Sentorr could not start'),
                    Text('$_error', textAlign: TextAlign.center),
                    TextButton(
                      // A remote has nothing else to go to.
                      autofocus: isAndroidTv,
                      onPressed: _start,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
