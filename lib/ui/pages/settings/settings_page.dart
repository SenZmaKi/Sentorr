import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../components/app_shell.dart';

import '../../components/buttons.dart';
import '../../components/inputs.dart';
import '../../components/page_switcher.dart';
import '../../components/section_header.dart';
import '../../shared/theme/theme.dart';
import 'settings_category.dart';
import 'settings_nav.dart';
import 'settings_panes.dart';
import 'settings_results.dart';
import 'settings_search.dart';
import '../../shared/layout/adaptive.dart';

final settingsRequestProvider =
    NotifierProvider<SettingsRequest, SettingsCategory?>(SettingsRequest.new);

class SettingsRequest extends Notifier<SettingsCategory?> {
  @override
  SettingsCategory? build() => null;
  void open(SettingsCategory category) => state = category;
  void clear() => state = null;
}

extension OpenSettings on WidgetRef {
  /// Opens Settings at [category].
  void openSettings(SettingsCategory category) {
    read(settingsRequestProvider.notifier).open(category);
    read(appDestinationProvider.notifier).go(AppDestination.settings);
  }
}

/// Settings in categories: a sidebar beside the open category from medium
/// (narrower there), a list that opens each category on compact. Search shows
/// matching settings from every category at once, best first, each group
/// naming its category; typos are forgiven only when nothing matches as typed.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _search = TextEditingController();

  /// Keeps the field's state, and so its focus, wherever layouts place it.
  final _searchKey = GlobalKey();
  final _panes = GlobalKey<SettingsPanesState>();
  SettingsCategory _category = SettingsCategory.available.first;

  /// The category opened on a narrow layout; null shows the list.
  SettingsCategory? _opened;
  String _query = '';

  /// Whether [_opened] shows over the search results it was found in.
  bool _overResults = false;

  /// Whether the search is retried forgiving typos, after finding nothing.
  bool _fuzzy = false;

  /// Whether neither try found anything; until then results may still be
  /// settling, so no message shows.
  bool _nothing = false;
  SettingsHits? _hits;

  /// How well each group of results matched. Taken once a search, so a
  /// setting changed from the results doesn't move under the pointer.
  Map<Object, int> _ranks = const {};
  bool _ranked = false;

  /// Whether Back last claimed from the shell, which then leaves it here.
  bool _claimsBack = false;

  /// The panes answer Back themselves.
  bool _panesTakeBack = false;

  /// Back closes an open category before the shell leaves settings.
  void _claimBack(bool claim) {
    if (claim == _claimsBack) return;
    _claimsBack = claim;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(pageBackProvider.notifier)
          .claim(AppDestination.settings, _claimsBack);
    });
  }

  @override
  void dispose() {
    _hits?.close();
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String value) {
    final query = value.trim();
    if (query == _query) return;
    setState(() {
      _query = query;
      _overResults = false;
      _fuzzy = false;
      _nothing = false;
      _renewHits();
    });
  }

  void _renewHits() {
    _hits?.close();
    _hits = _query.isEmpty ? null : SettingsHits(_onSettled);
    _ranked = false;
  }

  void _onSettled(Map<Object, int> ranks) {
    if (!mounted) return;
    if (ranks.isNotEmpty) {
      if (_ranked && !_nothing) return;
      setState(() {
        _nothing = false;
        if (!_ranked) _ranks = ranks;
        _ranked = true;
      });
    } else if (!_fuzzy) {
      setState(() {
        _fuzzy = true;
        _renewHits();
      });
    } else if (!_nothing) {
      setState(() => _nothing = true);
    }
  }

  bool get _atList => _opened == null && _query.isEmpty;
  bool get _showsResults => _query.isNotEmpty && !_overResults;

  /// Opens [category] in both layouts, so resizing the window keeps it. From
  /// search results it opens over them where they fill the page, and Back
  /// returns to them.
  void _open(SettingsCategory category, {bool keepSearch = false}) {
    _saveFields();
    if (!keepSearch) _clearQuery();
    setState(() {
      _category = category;
      _opened = category;
      _overResults = keepSearch;
    });
  }

  /// Back on a narrow layout: the category, the results, then the list.
  void _back() {
    _saveFields();
    if (_opened == null || _showsResults) {
      _clearQuery();
    } else {
      setState(() {
        _opened = null;
        _overResults = false;
      });
    }
  }

  /// Leaving a field saves it, which a touch elsewhere may not do.
  /// A remote has left it already, and must keep what it is on.
  void _saveFields() {
    if (context.input == InputMode.remote) return;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _clearQuery() {
    _search.clear();
    _setQuery('');
  }

  @override
  Widget build(BuildContext context) {
    final requested = ref.watch(settingsRequestProvider);
    if (requested != null) {
      _category = requested;
      _opened = requested;
      _overResults = false;
      _query = '';
      _search.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(settingsRequestProvider.notifier).clear();
        _panes.currentState?.enterContent();
      });
    }
    return LayoutBuilder(
      builder: (context, box) {
        final layout = LayoutSize(box.biggest);
        final gutter = gutterFor(layout);
        _claimBack(layout.compact ? !_atList : _panesTakeBack);
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, 0),
          child: layout.compact ? _narrowLayout() : _wideLayout(layout),
        );
      },
    );
  }

  Widget _wideLayout(LayoutSize layout) => SettingsPanes(
    key: _panes,
    layout: layout,
    search: _searchField(),
    active: _showsResults ? null : _category,
    onSelect: _open,
    searching: _query.isNotEmpty,
    onClearSearch: _clearQuery,
    onTakesBack: (takes) => setState(() => _panesTakeBack = takes),
    child: _showsResults ? _results(_openResult) : _page(_category),
  );

  /// Opens the [category] a result named, a remote going on to it.
  void _openResult(SettingsCategory category) {
    _open(category);
    _panes.currentState?.enterContent();
  }

  Widget _narrowLayout() {
    final opened = _showsResults ? null : _opened;
    return PopScope(
      canPop: _atList,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      // The search field keeps one place in one structure whether the
      // list or the results show, so typing never rebuilds it and drops
      // focus (and the keyboard) after the first character.
      child: PageSwitcher(
        child: opened != null
            ? Column(
                key: ValueKey(opened),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SButton.ghost(
                    label: _overResults ? 'Search results' : 'All settings',
                    icon: Icons.arrow_back_rounded,
                    onPressed: _back,
                  ),
                  const SizedBox(height: Space.s8),
                  Expanded(child: _page(opened)),
                ],
              )
            : Column(
                key: const ValueKey('settings navigation'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _searchField(),
                  const SizedBox(height: Space.s16),
                  Expanded(
                    child: _query.isNotEmpty
                        ? _results((c) => _open(c, keepSearch: true))
                        : ListView(
                            padding: const EdgeInsets.only(bottom: Space.s24),
                            children: [
                              SettingsNav(sidebar: false, onSelect: _open),
                            ],
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _searchField() => STextField(
    key: _searchKey,
    controller: _search,
    hint: 'Search settings',
    semanticLabel: 'Search settings',
    prefixIcon: Icons.search_rounded,
    onChanged: _setQuery,
    trailing: _query.isEmpty
        ? null
        : SIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Clear search',
            onPressed: _clearQuery,
          ),
  );

  Widget _results(ValueChanged<SettingsCategory> onOpen) => SettingsResults(
    query: _query,
    fuzzy: _fuzzy,
    nothing: _nothing,
    hits: _hits,
    ranks: _ranks,
    onOpen: onOpen,
  );

  Widget _page(SettingsCategory category) => SettingsScroll([
    SectionHeader(
      icon: category.icon,
      title: category.title,
      subtitle: category.subtitle,
    ),
    const SizedBox(height: Space.s24),
    ...category.groups,
  ]);
}
