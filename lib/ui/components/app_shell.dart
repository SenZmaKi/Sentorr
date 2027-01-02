import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/theme/theme.dart';
import '../../player/linked/linked_player.dart';
import '../shared/player_view.dart';
import '../shared/search_focus.dart';
import '../shared/title_route.dart';
import 'back_gesture.dart';
import 'devices/nearby_host.dart';
import 'focus_return.dart';
import 'motion.dart';
import 'bottom_nav.dart';
import 'page_stack.dart';
import 'preview_hint.dart';
import 'remote/remote.dart';
import 'search_shortcuts.dart';
import 'side_nav.dart';
import 'inert.dart';
import 'selection/selection.dart';
import 'surface.dart';
import 'typing/typing_bar.dart';
import '../shared/layout/adaptive.dart';

enum AppDestination {
  home(Icons.home_outlined, Icons.home_rounded, 'Home'),
  search(Icons.search, Icons.search, 'Search'),
  lists(Icons.bookmark_border_rounded, Icons.bookmark_rounded, 'Lists'),
  downloads(Icons.download_outlined, Icons.download_rounded, 'Downloads'),
  settings(Icons.settings_outlined, Icons.settings_rounded, 'Settings');

  const AppDestination(this.icon, this.selectedIcon, this.label);
  final IconData icon, selectedIcon;
  final String label;
}

/// The active top-level page; pages may switch it, e.g. a home call to search.
final appDestinationProvider =
    NotifierProvider<AppDestinationNotifier, AppDestination>(
      AppDestinationNotifier.new,
    );

class AppDestinationNotifier extends Notifier<AppDestination> {
  @override
  AppDestination build() => AppDestination.home;

  /// Shows [destination], closing any page opened over the current one,
  /// even when it is already shown.
  void go(AppDestination destination) {
    if (destination == AppDestination.search &&
        state == destination &&
        ref.read(openRoutesProvider).isEmpty) {
      ref.read(searchFocusProvider.notifier).request();
    }
    ref.read(openRoutesProvider.notifier).closeAll();
    state = destination;
  }
}

/// Destinations whose page takes Back itself, e.g. settings returning from
/// an open category to the list, before the shell does.
final pageBackProvider =
    NotifierProvider<PageBackNotifier, Set<AppDestination>>(
      PageBackNotifier.new,
    );

class PageBackNotifier extends Notifier<Set<AppDestination>> {
  @override
  Set<AppDestination> build() => const {};

  void claim(AppDestination page, bool claimed) {
    if (state.contains(page) == claimed) return;
    state = claimed ? {...state, page} : ({...state}..remove(page));
  }
}

/// Responsive navigation chrome: bottom bar when compact, a slim rail above.
/// Pages stay alive so scroll and input persist. Title and person pages
/// open over the current destination, inside the same chrome.
class AppShell extends ConsumerWidget {
  const AppShell({
    super.key,
    required this.pages,
    required this.titlePage,
    required this.personPage,
  });

  final Map<AppDestination, Widget> pages;
  final Widget Function(TitleRoute route) titlePage;
  final Widget Function(PersonRoute route) personPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appDestinationProvider);
    final opened = ref.watch(openRoutesProvider).lastOrNull;
    void go(AppDestination d) =>
        ref.read(appDestinationProvider.notifier).go(d);

    final content = Stack(
      fit: StackFit.expand,
      children: [
        FocusReturn(
          covered: opened != null,
          child: Inert(
            inert: opened != null,
            child: FadePageStack(
              index: current.index,
              children: [
                for (final d in AppDestination.values)
                  PageFocus(
                    active: opened == null && d == current,
                    child: pages[d] ?? const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        ),
        _RouteLayer(
          route: opened,
          builder: (route) => switch (route) {
            TitleRoute() => titlePage(route),
            PersonRoute() => personPage(route),
          },
        ),
      ],
    );
    // As in Senpwai, on every platform: Back returns to Home before it
    // leaves the app. An opened page always takes Back first.
    // Read outside the Scaffold, which hides the inset from its body.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    // A full player sits above the shell and handles Back itself; a docked
    // one leaves Back to the app beneath it.
    final playing =
        ref.watch(playerOpenProvider) &&
        ref.watch(playerViewProvider) != PlayerView.mini;
    final pageBack =
        opened == null && ref.watch(pageBackProvider).contains(current);
    // Leaving a selection comes before leaving its page.
    final selecting = ref.watch(activeSelectionProvider) != null;
    final canPop =
        !playing &&
        !selecting &&
        !pageBack &&
        opened == null &&
        current == AppDestination.home;
    // Desktop inputs (Escape, mouse back, a trackpad swipe) arrive as the
    // same pop as Android's Back, so the PopScope below decides for all.
    final body = BackGesture(
      enabled: !canPop && !playing,
      child: PreviewHintHost(
        enabled: !playing,
        child: TypingBarHost(
          child: NearbyHost(enabled: !playing, child: content),
        ),
      ),
    );
    final shell = PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || playing || selecting || pageBack) return;
        if (opened != null) {
          ref.read(openRoutesProvider.notifier).back();
        } else {
          go(AppDestination.home);
        }
      },
      child: Scaffold(
        body: ResponsiveBuilder(
          builder: (context, layout) {
            if (layout.compact) {
              return Column(
                children: [
                  // Pages always sit on surface, as on the wider panel layout.
                  Expanded(
                    child: ColoredBox(
                      color: context.colors.surface,
                      child: SafeArea(bottom: false, child: body),
                    ),
                  ),
                  // The keyboard needs the room; the bar returns with it.
                  if (!keyboard) BottomNavBar(current: current, onSelect: go),
                ],
              );
            }
            final remote = context.input == InputMode.remote;
            return SafeArea(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FocusRail(
                    child: SideNav(
                      current: current,
                      onSelect: (d) {
                        FocusRail.chosen(context);
                        go(d);
                      },
                    ),
                  ),
                  // Pages sit on a panel above the canvas the nav shares.
                  Expanded(
                    // A phone on its side keeps every row for the page.
                    child: layout.phoneLandscape
                        ? ColoredBox(color: context.colors.surface, child: body)
                        : Padding(
                            // With a page's own gutter, this keeps its
                            // controls clear of a television's edges.
                            padding: EdgeInsets.fromLTRB(
                              0,
                              Space.s8,
                              remote ? Space.s24 : Space.s8,
                              Space.s8,
                            ),
                            child: DepthBox(
                              style: context.depth.of(SurfaceDepth.panel),
                              radius: Radii.panel,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  Radii.panel,
                                ),
                                child: body,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    return SearchShortcuts(enabled: !playing, child: shell);
  }
}

/// Fades the topmost opened page in over the destination, and between
/// stacked pages.
class _RouteLayer extends StatelessWidget {
  const _RouteLayer({required this.route, required this.builder});

  final OpenRoute? route;
  final Widget Function(OpenRoute route) builder;

  @override
  Widget build(BuildContext context) {
    final route = this.route;
    return AnimatedSwitcher(
      duration: reduceMotion(context) ? Duration.zero : Motion.reveal,
      switchInCurve: Motion.enter,
      switchOutCurve: Motion.change,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          // A page fading out must not keep or catch a remote's focus.
          for (final page in [...previous, ?current])
            ExcludeFocus(
              key: page.key,
              excluding: page != current && context.input == InputMode.remote,
              child: page,
            ),
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.012),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: route == null
          ? const SizedBox.shrink(key: ValueKey('no page'))
          : KeyedSubtree(
              key: ObjectKey(route),
              child: PageFocus(child: builder(route)),
            ),
    );
  }
}
