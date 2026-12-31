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
/// matching settings from every category at once, each group naming its
/// category; typos are forgiven only when nothing matches as typed.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _search = TextEditingController();

  /// Keeps the field's state, and so its focus, wherever layouts place it.
  final _searchKey = GlobalKey();
  SettingsCategory _category = SettingsCategory.torrents;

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

  /// Whether Back last claimed from the shell, which then leaves it here.
  bool _claimsBack = false;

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
  }

  void _onSettled(bool found) {
    if (!mounted) return;
    if (found) {
      if (_nothing) setState(() => _nothing = false);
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
  void _saveFields() => FocusManager.instance.primaryFocus?.unfocus();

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
        if (mounted) ref.read(settingsRequestProvider.notifier).clear();
      });
    }
    return LayoutBuilder(
      builder: (context, box) {
        final layout = LayoutSize(box.biggest);
        final gutter = gutterFor(layout);
        _claimBack(layout.compact && !_atList);
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, 0),
          child: layout.compact ? _narrowLayout() : _wideLayout(layout),
        );
      },
    );
  }

  /// Sidebar, gap and the content's reading cap: on expanded and large
  /// windows the pair centres instead of hugging the left edge. Medium
  /// narrows the sidebar and gap so the content keeps its room.
  Widget _wideLayout(LayoutSize layout) {
    final sidebar = layout.pick(compact: 200.0, expanded: 240.0);
    final gap = layout.pick(compact: Space.s24, expanded: Space.s32);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: sidebar + gap + SettingsScroll.maxWidth,
        ),
        child: _sidebarLayout(sidebar, gap),
      ),
    );
  }

  Widget _sidebarLayout(double sidebar, double gap) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: sidebar,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _searchField(),
            const SizedBox(height: Space.s16),
            Expanded(
              child: SingleChildScrollView(
                child: SettingsNav(
                  active: _showsResults ? null : _category,
                  onSelect: _open,
                ),
              ),
            ),
          ],
        ),
      ),
      SizedBox(width: gap),
      Expanded(child: _showsResults ? _results(_open) : _categories(_category)),
    ],
  );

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

  Widget _categories(SettingsCategory active) => PageSwitcher(
    child: KeyedSubtree(key: ValueKey(active), child: _page(active)),
  );

  Widget _results(ValueChanged<SettingsCategory> onOpen) => SettingsResults(
    query: _query,
    fuzzy: _fuzzy,
    nothing: _nothing,
    hits: _hits,
    onOpen: onOpen,
  );

  Widget _page(SettingsCategory category) => SettingsScroll([
    SectionHeader(
      icon: category.icon,
      title: category.title,
      subtitle: category.subtitle,
    ),
    const SizedBox(height: Space.s24),
    category.content,
  ]);
}
