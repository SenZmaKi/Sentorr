import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../imdb/providers.dart';
import '../../../shared/net/online.dart';
import '../../../titles/person.dart';
import '../../components/load_error.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/open_link.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';
import '../player/mini_clearance.dart';
import '../title/hero_stop.dart';
import '../title/route_memory.dart';
import '../title/row_focus.dart';
import '../title/title_shelves.dart';
import 'filmography.dart';
import 'biography_sheet.dart';
import 'no_filmography.dart';
import 'person_hero.dart';
import 'person_shelves.dart';
import 'person_trivia.dart';

/// Everything about one person: a hero with who they are, what they are
/// known for, their biography and facts, a filmography by role, photos
/// and trivia. Opens over the current destination like a title page, and
/// Back returns to the page that opened it.
class PersonPage extends ConsumerStatefulWidget {
  const PersonPage({super.key, required this.route});

  final PersonRoute route;

  @override
  ConsumerState<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends ConsumerState<PersonPage> {
  final _filmographyKey = GlobalKey();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String get _id => widget.route.person.id;

  void _showFilmography() {
    final target = _filmographyKey.currentContext;
    if (target == null) return;
    if (context.input == InputMode.remote) {
      focusSection(target, choice: true);
      return;
    }
    Scrollable.ensureVisible(
      target,
      duration: reduceMotion(context) ? Duration.zero : Motion.artwork,
      curve: Motion.change,
    );
  }

  @override
  Widget build(BuildContext context) =>
      RouteMemory(route: widget.route, scroll: _scroll, child: _page(context));

  Widget _page(BuildContext context) {
    final details = ref.watch(personDetailsProvider(_id));
    final online = ref.watch(onlineProvider);
    final d = details.value;
    final loading = d == null && details.isLoading;
    final credits = d == null ? null : ref.watch(personCreditsProvider(_id));
    final worked = credits != null && credits.items.isNotEmpty;
    // More may turn out to be watchable while credits are still coming.
    final settled =
        credits != null && (!credits.hasMore || credits.error != null);
    void retry() => ref.read(personDetailsProvider(_id).notifier).retry();
    void imdb([String page = '']) =>
        openLink(context, Uri.parse('https://www.imdb.com/name/$_id/$page'));
    return ColoredBox(
      color: context.colors.surface,
      child: RevealMemory(
        child: LayoutBuilder(
          builder: (context, box) {
            final shelves = TitleShelfLayout(
              context,
              layout: LayoutSize(box.biggest),
            );
            final wide = shelves.layout.expanded;
            Widget padded(Widget child) =>
                Padding(padding: shelves.insets.horizontal, child: child);
            final photos = d != null && d.images.isNotEmpty
                ? PhotosShelf(personId: _id, layout: shelves)
                : null;
            final remote = context.input == InputMode.remote;
            final sections = <Widget>[
              padded(
                HeroStop(
                  child: PersonHero(
                    person: widget.route.person,
                    details: d,
                    loading: loading,
                    onBack: () => ref.read(openRoutesProvider.notifier).back(),
                    onFilmography: worked ? _showFilmography : null,
                    onBiography:
                        d == null || (d.bio == null && personFacts(d).isEmpty)
                        ? null
                        : () => showBiography(context, d),
                    onImdb: imdb,
                  ),
                ),
              ),
              if (details.hasError && d == null)
                padded(
                  InitialFocus(
                    child: LoadError(
                      message: online
                          ? "Couldn't load this person's profile. "
                                'Check your connection.'
                          : "You're offline, and this person's profile isn't "
                                "saved on this device. It loads once you're "
                                'back online.',
                      onRetry: retry,
                    ),
                  ),
                )
              else if (d != null && d.missing.isNotEmpty)
                padded(
                  LoadError(
                    message:
                        "IMDb didn't send everything. Missing: "
                        '${d.missing.map((s) => s.label).join(', ')}.',
                    onRetry: retry,
                  ),
                ),
              if (loading)
                KnownForShelf(known: null, layout: shelves)
              else if (d != null && d.knownFor.isNotEmpty)
                KnownForShelf(known: d.knownFor, layout: shelves),
              // A remote would have to pass every credit to reach them.
              if (remote) ?photos,
              if (loading || worked)
                padded(
                  Filmography(
                    key: _filmographyKey,
                    personId: _id,
                    credits: credits,
                    professions: d?.professions ?? const [],
                    categoryId: widget.route.categoryId,
                    compact: shelves.compact,
                    onOpen: ref.openTitle,
                    onRetry: ref
                        .read(personCreditsProvider(_id).notifier)
                        .loadRest,
                  ),
                )
              else if (d != null &&
                  settled &&
                  !d.missing.contains(PersonSection.filmography))
                padded(NoFilmography(name: d.name, onImdb: imdb)),
              if (!remote) ?photos,
              if (d != null && (d.trivia.isNotEmpty || d.quotes.isNotEmpty))
                padded(
                  PersonTrivia(
                    trivia: d.trivia,
                    quotes: d.quotes,
                    wide: wide,
                    onMore: (page) => imdb('$page/'),
                  ),
                ),
            ];
            // Built in full rather than lazily, so Filmography in the hero
            // can always find the section to scroll to.
            return SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.only(
                top: shelves.gutter,
                bottom: shelves.gutter * 2 + miniPlayerClearance(context, ref),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, s) in sections.indexed)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : Space.s48),
                      child: s,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
