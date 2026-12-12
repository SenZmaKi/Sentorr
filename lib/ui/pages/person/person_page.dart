import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../imdb/providers.dart';
import '../../../shared/net/online.dart';
import '../../components/load_error.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';
import '../title/title_shelves.dart';
import 'filmography.dart';
import 'biography_sheet.dart';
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
    Scrollable.ensureVisible(
      target,
      duration: reduceMotion(context) ? Duration.zero : Motion.artwork,
      curve: Motion.change,
    );
  }

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(personDetailsProvider(_id));
    final online = ref.watch(onlineProvider);
    final d = details.value;
    final loading = d == null && details.isLoading;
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
            final sections = <Widget>[
              padded(
                PersonHero(
                  person: widget.route.person,
                  details: d,
                  loading: loading,
                  onBack: () => ref.read(openRoutesProvider.notifier).back(),
                  onFilmography: d == null || d.credits.isEmpty
                      ? null
                      : _showFilmography,
                  onBiography:
                      d == null || (d.bio == null && personFacts(d).isEmpty)
                      ? null
                      : () => showBiography(context, d),
                  onImdb: () => launchUrl(
                    Uri.parse('https://www.imdb.com/name/$_id/'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
              if (details.hasError && d == null && online)
                padded(
                  LoadError(
                    message:
                        "Couldn't load this person's profile. "
                        'Check your connection.',
                    onRetry: () => ref.invalidate(personDetailsProvider(_id)),
                  ),
                ),
              if (loading)
                KnownForShelf(known: null, layout: shelves)
              else if (d != null && d.knownFor.isNotEmpty)
                KnownForShelf(known: d.knownFor, layout: shelves),
              if (loading || (d != null && d.credits.isNotEmpty))
                padded(
                  Filmography(
                    key: _filmographyKey,
                    credits: d?.credits,
                    compact: shelves.compact,
                    onOpen: ref.openTitle,
                  ),
                ),
              if (d != null && d.images.isNotEmpty)
                PhotosShelf(
                  photos: d.images,
                  total: d.imageTotal,
                  layout: shelves,
                ),
              if (d != null && (d.trivia.isNotEmpty || d.quotes.isNotEmpty))
                padded(
                  PersonTrivia(trivia: d.trivia, quotes: d.quotes, wide: wide),
                ),
            ];
            // Built in full rather than lazily, so Filmography in the hero
            // can always find the section to scroll to.
            return SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.only(
                top: shelves.gutter,
                bottom: shelves.gutter * 2,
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
