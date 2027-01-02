import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/notifier.dart';
import '../shared/app_activity.dart';
import '../pages/downloads/downloads_page.dart';
import '../pages/home/home_page.dart';
import '../pages/download_review/review_host.dart';
import '../pages/launch/launch_host.dart';
import '../pages/player/player_host.dart';
import '../pages/search/search_page.dart';
import '../pages/lists/lists_page.dart';
import '../pages/settings/settings_page.dart';
import '../pages/person/person_page.dart';
import '../pages/title/title_page.dart';
import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'app_shell.dart';
import 'app_icon_sync.dart';
import 'error_toasts.dart';
import 'github_star_prompt.dart';
import 'notification_taps.dart';
import 'remote/remote.dart';
import 'video_test_offer.dart';
import '../shared/layout/device_preview.dart';
import '../../shared/android_tv.dart';
import '../../shared/application_identity.dart';

class SentorrApp extends ConsumerStatefulWidget {
  const SentorrApp({super.key});
  @override
  ConsumerState<SentorrApp> createState() => _SentorrAppState();
}

class _SentorrAppState extends ConsumerState<SentorrApp> {
  // Known before the first frame, unless startup gave up waiting.
  bool _isTv = isAndroidTv;

  @override
  void initState() {
    super.initState();
    if (_isTv) return;
    detectAndroidTv().then((tv) {
      if (mounted && tv) setState(() => _isTv = tv);
    });
  }

  @override
  Widget build(BuildContext context) {
    final input =
        DevicePreview.current?.input ??
        (_isTv ? InputMode.remote : InputMode.platform);
    final home = VideoTestOffer(
      child: LaunchHost(
        child: DownloadReviewHost(
          child: PlayerHost(
            child: AppShell(
              pages: const {
                AppDestination.home: HomePage(),
                AppDestination.search: SearchPage(),
                AppDestination.lists: ListsPage(),
                AppDestination.downloads: DownloadsPage(),
                AppDestination.settings: SettingsPage(),
              },
              titlePage: (route) => TitlePage(route: route),
              personPage: (route) => PersonPage(route: route),
            ),
          ),
        ),
      ),
    );
    return MaterialApp(
      title: ApplicationIdentity.name,
      debugShowCheckedModeBanner: false,
      theme: buildSentorrTheme(Brightness.light, input: input),
      darkTheme: buildSentorrTheme(Brightness.dark, input: input),
      themeMode: ref.watch(
        settingsProvider.select((settings) => settings.themeMode),
      ),
      builder: (context, child) => AppActivity(
        child: AdaptiveScope(
          input: input,
          child: RemoteHost(
            child: AppIconSync(
              child: NotificationTaps(child: ErrorToasts(child: child!)),
            ),
          ),
        ),
      ),
      home: kReleaseMode ? GithubStarPromptHost(child: home) : home,
    );
  }
}
