import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'settings_match.dart';

export 'settings_match.dart';

/// A setting that can be found by search.
abstract interface class SettingsSearchable {
  SettingsTerms get terms;
}

/// Collects how well each group under one search matches, by the slot it
/// shows in, and tells the page once a frame has settled them.
class SettingsHits {
  SettingsHits(this._onSettled);

  final ValueChanged<Map<Object, int>> _onSettled;
  final _found = <Object, (Object?, int)>{};
  var _scheduled = false;
  var _closed = false;

  /// Stops reporting, e.g. once a newer search replaces this one.
  void close() => _closed = true;

  void report(Object group, Object? slot, int score) {
    _found[group] = (slot, score);
    if (_scheduled || _closed) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (_closed) return;
      final best = <Object, int>{};
      for (final (slot, score) in _found.values) {
        if (slot == null || score <= (best[slot] ?? 0)) continue;
        best[slot] = score;
      }
      _onSettled(best);
    });
  }
}

/// The search in effect below, the category whose settings it shows and
/// where groups say whether they matched. With no search every setting
/// shows; [category] is only set while results from many categories show.
class SettingsQuery extends InheritedWidget {
  const SettingsQuery({
    super.key,
    required this.search,
    required super.child,
    this.hits,
    this.slot,
    this.category,
    this.onOpenCategory,
  });

  final SettingsSearch? search;
  final SettingsHits? hits;

  /// The place among the results that groups below report [hits] for.
  final Object? slot;
  final String? category;

  /// Opens [category] on its own page, leaving the search.
  final VoidCallback? onOpenCategory;

  static SettingsQuery? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsQuery>();

  @override
  bool updateShouldNotify(SettingsQuery old) =>
      search?.text != old.search?.text ||
      search?.fuzzy != old.search?.fuzzy ||
      hits != old.hits ||
      slot != old.slot ||
      category != old.category;
}
