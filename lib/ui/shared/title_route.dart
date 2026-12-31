import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../imdb/models.dart';

/// A page opened over the current destination: a title or a person.
sealed class OpenRoute {
  const OpenRoute();
}

/// A part of a title page a link can land on.
enum TitleSection { episodes, collection }

/// One open title page. [season] preselects a series season, e.g. when it
/// was opened from one of its episodes.
class TitleRoute extends OpenRoute {
  const TitleRoute(this.title, {this.season, this.episodeId, this.section});

  final ImdbTitle title;
  final int? season;

  /// Episode to reveal and briefly highlight within the chosen season.
  final String? episodeId;

  /// Section to scroll to; an [episodeId] scrolls to its own row instead.
  final TitleSection? section;
}

/// One open person page, from what a credit already knows about them so
/// the page can show their name and face before their profile arrives.
class PersonRoute extends OpenRoute {
  const PersonRoute(this.person, {this.categoryId});

  final ImdbPerson person;

  /// The role that led here, e.g. `director`: the work shown first.
  final String? categoryId;
}

/// Pages opened over the current destination, most recent last. Opening a
/// recommendation or a cast member stacks it; Back returns to the one
/// before.
final openRoutesProvider =
    NotifierProvider<OpenRoutesNotifier, List<OpenRoute>>(
      OpenRoutesNotifier.new,
    );

class OpenRoutesNotifier extends Notifier<List<OpenRoute>> {
  @override
  List<OpenRoute> build() => const [];

  /// A link into the title already open moves it there, rather than
  /// leaving a second copy for Back to return to.
  void open(
    ImdbTitle title, {
    int? season,
    String? episodeId,
    TitleSection? section,
  }) {
    final here = switch (state.lastOrNull) {
      TitleRoute(title: ImdbTitle(:final id)) => id == title.id,
      _ => false,
    };
    if (here && season == null && episodeId == null && section == null) return;
    state = [
      ...here ? state.sublist(0, state.length - 1) : state,
      TitleRoute(title, season: season, episodeId: episodeId, section: section),
    ];
  }

  void openPerson(ImdbPerson person, {String? categoryId}) {
    if (state.lastOrNull case PersonRoute(person: ImdbPerson(:final id))
        when id == person.id) {
      return;
    }
    state = [...state, PersonRoute(person, categoryId: categoryId)];
  }

  void back() {
    if (state.isNotEmpty) state = state.sublist(0, state.length - 1);
  }

  void closeAll() {
    if (state.isNotEmpty) state = const [];
  }
}

extension OpenTitle on WidgetRef {
  void openTitle(
    ImdbTitle title, {
    int? season,
    String? episodeId,
    TitleSection? section,
  }) =>
      read(openRoutesProvider.notifier)
          .open(title, season: season, episodeId: episodeId, section: section);

  void openPerson(ImdbPerson person, {String? categoryId}) =>
      read(openRoutesProvider.notifier)
          .openPerson(person, categoryId: categoryId);
}
