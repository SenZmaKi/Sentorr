import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../components/page_switcher.dart';
import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'settings_category.dart';
import 'settings_nav.dart';
import 'settings_results.dart';

/// Settings from medium up: the search and categories in a sidebar, what
/// they show beside it.
///
/// With a TV remote Left and Right go between the two, moving to a category
/// shows it, choosing it goes on to its settings, and Back returns from those to the category,
/// then lets the shell leave.
class SettingsPanes extends StatefulWidget {
  const SettingsPanes({
    super.key,
    required this.layout,
    required this.search,
    required this.active,
    required this.onSelect,
    required this.searching,
    required this.onClearSearch,
    required this.onTakesBack,
    required this.child,
  });

  final LayoutSize layout;
  final Widget search;

  /// The category [child] shows; null while it shows search results.
  final SettingsCategory? active;
  final ValueChanged<SettingsCategory> onSelect;
  final bool searching;
  final VoidCallback onClearSearch;

  /// Told as Back starts or stops being for the page rather than the shell.
  final ValueChanged<bool> onTakesBack;
  final Widget child;

  @override
  State<SettingsPanes> createState() => SettingsPanesState();
}

class SettingsPanesState extends State<SettingsPanes> {
  final _nav = GlobalKey<FocusSpotState>();
  final _content = GlobalKey<FocusSpotState>();

  /// Where a remote's focus is; both false for any other input.
  bool _inPage = false, _inContent = false;

  /// The remote went past the first focus, which must not draw it back when
  /// a setting takes others away with it.
  bool _moved = false;

  /// What the page last heard of who takes Back.
  bool _told = false;

  bool get _remote => context.input == InputMode.remote;
  bool get _takesBack =>
      _remote && (_inContent || (_inPage && widget.searching));

  @override
  void didUpdateWidget(SettingsPanes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searching) _moved = true;
    _report();
  }

  void _focused({bool? page, bool? content}) {
    if (!mounted) return;
    setState(() {
      _inPage = page ?? _inPage;
      _inContent = content ?? _inContent;
      _moved |= _inContent;
    });
    _report();
  }

  /// Tells the page after the frame, as this may come while it builds.
  void _report() {
    final takes = _takesBack;
    if (takes == _told) return;
    _told = takes;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && takes == _told) widget.onTakesBack(takes);
      })
      ..scheduleFrame();
  }

  /// Sends a remote's focus to the first of the settings shown.
  void enterContent() => _content.currentState?.focus();

  void _select(SettingsCategory category) {
    widget.onSelect(category);
    enterContent();
  }

  /// Moving along the categories shows each, but not in place of results.
  void _preview(SettingsCategory category) {
    if (!_remote || widget.active == null || widget.active == category) return;
    _moved = true;
    widget.onSelect(category);
  }

  /// Right goes on to the settings even when none are level with a category.
  KeyEventResult _navKey(FocusNode _, KeyEvent event) {
    if (!_remote ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    enterContent();
    return KeyEventResult.handled;
  }

  void _back() {
    if (widget.searching) widget.onClearSearch();
    _nav.currentState?.focus();
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    // On expanded and large windows the pair centres instead of hugging the
    // left edge. Medium narrows the sidebar and gap so the content keeps its
    // room.
    final sidebar = layout.pick(compact: 200.0, expanded: 240.0);
    final gap = layout.pick(compact: Space.s24, expanded: Space.s32);
    final panes = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: sidebar + gap + SettingsScroll.maxWidth,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: sidebar,
              child: FocusGroup(child: _sidebar()),
            ),
            SizedBox(width: gap),
            Expanded(child: _pane()),
          ],
        ),
      ),
    );
    if (!_remote) return panes;
    return PopScope(
      canPop: !_takesBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _takesBack) _back();
      },
      child: FocusSpot(
        onFocusChange: (focused) => _focused(page: focused),
        child: panes,
      ),
    );
  }

  Widget _sidebar() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      widget.search,
      const SizedBox(height: Space.s16),
      Expanded(
        child: FocusSpot(
          key: _nav,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onKeyEvent: _navKey,
            child: FocusScroll(
              child: SettingsNav(
                active: widget.active,
                startsHere: !_moved,
                onSelect: _select,
                onFocused: _preview,
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _pane() => FocusSpot(
    key: _content,
    onFocusChange: (focused) => _focused(content: focused),
    child: widget.active == null
        ? widget.child
        // What is on its way out would still take focus.
        : _remote
        ? KeyedSubtree(key: ValueKey(widget.active), child: widget.child)
        : PageSwitcher(
            child: KeyedSubtree(
              key: ValueKey(widget.active),
              child: widget.child,
            ),
          ),
  );
}
