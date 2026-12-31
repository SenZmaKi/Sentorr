import 'package:flutter/widgets.dart';

import '../../../search/models.dart';
import '../../components/remote/focus_group.dart' show FocusGroupState;

/// Takes a TV remote from the search field to the results it asked for:
/// after the keyboard's search key, a recent search or a See all, focus
/// waits in the [field] and goes to the first result once there is one,
/// unless the viewer moves or types meanwhile.
class SearchRemote {
  SearchRemote(this.field) {
    field.addListener(() {
      if (!field.hasFocus) _waiting = false;
    });
  }

  final FocusNode field;

  /// Goes on the results' `FocusGroup.grid`.
  final grid = GlobalKey<FocusGroupState>();
  bool _waiting = false;

  SearchState _left = const SearchState();

  /// Notes what Search showed as something else covers or replaces it.
  void left(SearchState state) => _left = state;

  /// Whether another page asked for the search now in [state] meanwhile.
  bool askedSince(SearchState state) =>
      !identical(state.query, _left.query) ||
      state.results.loading && !_left.results.loading;

  void awaitResults() {
    field.requestFocus();
    _waiting = true;
  }

  void cancel() => _waiting = false;

  /// Call after the frame that shows [results].
  void settle(SearchResults results) {
    if (!_waiting || results.loading) return;
    _waiting = false;
    if (results.items.isNotEmpty) grid.currentState?.enterFirst();
  }

  /// Back to the result last focused, e.g. from a control beneath them that
  /// is about to go.
  void backToGrid() => grid.currentState?.recover();
}
