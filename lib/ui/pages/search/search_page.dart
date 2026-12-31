import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../search/notifier.dart';
import '../../../search/recent.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/app_shell.dart';
import '../../components/content_column.dart';
import '../../components/motion.dart';
import '../../shared/search_focus.dart';
import '../../shared/theme/theme.dart';
import 'active_filters.dart';
import 'people_row.dart';
import 'recent_searches.dart';
import 'search_field.dart';
import 'search_filter_sheet.dart';
import 'search_filters.dart';
import 'search_results.dart';
import 'search_toolbar.dart';
import '../../shared/layout/adaptive.dart';

/// IMDb catalog search: a title field, collapsible filters summarised as
/// removable chips, ordering, people the name fits, and an endlessly
/// scrolling poster grid. With no term it offers recent searches and browses
/// the most popular movies and series.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  // How close to the end of the grid the next page starts loading.
  static const _prefetchExtent = 800.0;

  final _scroll = ScrollController();
  final _term = TextEditingController();
  final _termFocus = FocusNode();
  bool _visited = false;
  bool _filtersOpen = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _term.addListener(() => setState(() {}));
    // The destination changed before this page was first built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_here) return;
      final asked = ref.read(searchFocusProvider) > 0;
      if (asked || context.input.canHover) _focusTerm();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _term.dispose();
    _termFocus.dispose();
    super.dispose();
  }

  bool get _here => ref.read(appDestinationProvider) == AppDestination.search;

  /// Ready to type, with what was searched selected so typing replaces it.
  void _focusTerm() {
    if (_termFocus.hasFocus) {
      // Focus alone will not bring back a keyboard closed with Back.
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    }
    _termFocus.requestFocus();
    _term.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _term.text.length,
    );
  }

  void _toTop() {
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  void _submit(String term) {
    ref.read(searchProvider.notifier).submit();
    ref.read(recentSearchesProvider.notifier).add(term);
  }

  void _toggleFilters() {
    // A bound still being typed applies when its field loses focus.
    if (_filtersOpen) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _filtersOpen = !_filtersOpen);
  }

  void _maybeLoadMore() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < _prefetchExtent) {
      ref.read(searchProvider.notifier).loadMore();
    }
  }

  void _clearTerm() {
    _term.clear();
    ref.read(searchProvider.notifier).setTerm('');
    _termFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final here = ref.watch(appDestinationProvider) == AppDestination.search;
    // Start the initial search once, when this destination is first shown.
    if (!_visited && !here) return const SizedBox.shrink();
    _visited = true;
    ref.listen(appDestinationProvider, (_, next) {
      if (next != AppDestination.search) return;
      ref
          .read(searchProvider.notifier)
          .resume(atTop: !_scroll.hasClients || _scroll.offset <= 0);
      // Focusing would raise a touch keyboard over the results.
      if (!context.input.canHover) return;
      // After the page stack stops excluding this page from focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _here) _focusTerm();
      });
    });
    ref.listen(searchFocusProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_here) return;
        _toTop();
        _focusTerm();
      });
    });
    // New results are read from the top.
    ref.listen(searchProvider.select((s) => s.results.loading), (_, loading) {
      if (loading) _toTop();
    });
    // A search started elsewhere, e.g. a Home row's See all.
    ref.listen(searchProvider.select((s) => s.query.term), (_, term) {
      if (_term.text != term) _term.text = term;
    });
    // A page that does not fill the viewport never scrolls to ask for more.
    ref.listen(searchProvider.select((s) => s.results), (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeLoadMore());
    });
    return LayoutBuilder(
      builder: (context, box) {
        final insets = ContentInsets(box.maxWidth);
        final gutter = insets.gutter;
        final side = insets.side;
        final layout = LayoutSize(box.biggest);
        // Phones open the filters as a sheet rather than pushing the
        // results a screen down; wider layouts expand them under the field.
        final sheetFilters = layout.compact;
        // Where height is scarce the field floats back in on any upward
        // scroll, so refining the search never means scrolling to the top.
        final floatField = layout.compact || context.screen.short;
        return Scrollbar(
          controller: _scroll,
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: context.input.isTouch
                ? ScrollViewKeyboardDismissBehavior.onDrag
                : ScrollViewKeyboardDismissBehavior.manual,
            slivers: [
              if (floatField)
                SliverFloatingHeader(
                  child: ColoredBox(
                    color: context.colors.surface,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        side,
                        gutter,
                        side,
                        Space.s8,
                      ),
                      child: _field(sheetFilters: sheetFilters),
                    ),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  side,
                  floatField ? Space.s8 : gutter,
                  side,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: _header(
                    context,
                    sheetFilters: sheetFilters,
                    field: !floatField,
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, Space.s24, side, gutter * 2),
                sliver: const SearchResults(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _field({required bool sheetFilters}) => SearchField(
    controller: _term,
    focusNode: _termFocus,
    onSubmitted: _submit,
    onClear: _clearTerm,
    compact: sheetFilters,
    filtersOpen: _filtersOpen && !sheetFilters,
    onFilters: sheetFilters ? _showFilterSheet : _toggleFilters,
  );

  void _showFilterSheet() => showAdaptiveSheet<void>(
    context,
    builder: (context) => const SearchFilterSheet(),
  );

  Widget _header(
    BuildContext context, {
    required bool sheetFilters,
    required bool field,
  }) {
    final filterCount = ref.watch(
      searchProvider.select((s) => s.query.filterCount),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (field) _field(sheetFilters: sheetFilters),
        if (!sheetFilters)
          AnimatedSize(
            duration: reduceMotion(context) ? Duration.zero : Motion.panel,
            curve: Motion.change,
            alignment: Alignment.topCenter,
            child: _filtersOpen
                ? const Padding(
                    padding: EdgeInsets.only(top: Space.s24),
                    child: SearchFilters(),
                  )
                : const SizedBox(width: double.infinity),
          ),
        if (filterCount > 0) ...[
          const SizedBox(height: Space.s16),
          const ActiveFilters(),
        ],
        if (_term.text.isEmpty) const RecentSearchChips(),
        const PeopleRow(),
        const SizedBox(height: Space.s24),
        const SearchToolbar(),
      ],
    );
  }
}
