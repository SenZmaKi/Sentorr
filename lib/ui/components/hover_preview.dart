import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'interactive.dart';
import 'motion.dart';
import 'preview_hint.dart';
import 'preview_host.dart';
import 'preview_layout.dart';
import 'preview_sheet.dart';
import 'scroll_beneath.dart';

/// Lets a containing page keep the preview's shelf in place during updates.
class HoverPreviewVisibility extends Notification {
  const HoverPreviewVisibility(this.visible);

  final bool visible;
}

/// Where the preview sits horizontally over its tile.
enum PreviewAlign {
  /// Centred, for posters and stills.
  center,

  /// From the tile's leading edge, for wide rows led by artwork.
  start,
}

/// Floats a richer card over a tile once the pointer deliberately rests on
/// its artwork (the [HoverPreviewTrigger] inside it), covering the tile and
/// spilling past it rather than moving its neighbours.
///
/// Only intent opens it: the pointer must itself move onto the artwork and
/// settle there for [delay]. Content scrolling under a still pointer, a
/// sweep across a row, or a scroll during the wait never does.
/// Mouse only: touch taps go straight to the tile, and keyboard focus keeps
/// the tile's own artwork zoom. One preview is shown at a time. Everyone
/// else gets the same card in a sheet ([showPreviewSheet]): a long press on
/// touch, holding the tile's own key (or the menu key) with a keyboard or
/// remote, and a named action for screen readers.
class HoverPreview extends StatefulWidget {
  const HoverPreview({
    super.key,
    required this.preview,
    required this.child,
    this.align = PreviewAlign.center,
    this.width,
  });

  /// Builds the floating card; null disables the preview.
  final WidgetBuilder? preview;
  final Widget child;
  final PreviewAlign align;

  /// Defaults to half again the tile's width, within 300–400.
  final double? width;

  /// How long the pointer must stay settled before a preview opens.
  static const delay = Duration(milliseconds: 400);

  /// Movement beyond this restarts the wait: the pointer is still travelling.
  static const settleRadius = 6.0;

  /// Opens the preview of the tile around [context] as a sheet.
  static void openSheet(BuildContext context) => context
      .getInheritedWidgetOfExactType<_TriggerScope>()
      ?.state
      ._showSheet();

  @override
  State<HoverPreview> createState() => _HoverPreviewState();
}

class _HoverPreviewState extends State<HoverPreview>
    with SingleTickerProviderStateMixin {
  static _HoverPreviewState? _shown;

  // Crossing from tile to preview (which covers it) briefly leaves both.
  static const _grace = Duration(milliseconds: 80);

  final _portal = OverlayPortalController();
  late final _t =
      AnimationController(
        vsync: this,
        duration: Motion.reveal,
        reverseDuration: Motion.hover,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) _remove();
      });
  late final _curve = CurvedAnimation(
    parent: _t,
    curve: Motion.enter,
    reverseCurve: Motion.change,
  );
  Timer? _showTimer;
  Timer? _hideTimer;
  bool _overTile = false;
  bool _overPreview = false;

  // A menu or dialog opened from the card is in use.
  bool _held = false;

  // Closed with Escape: stays closed until the pointer leaves the tile.
  bool _declined = false;

  // Tells the page the card went, even when its tile goes first.
  NotificationListener<HoverPreviewVisibility>? _watcher;

  late final _beneath = ScrollBeneath(context);

  void _hold(bool held) {
    _held = held;
    if (held) {
      _hideTimer?.cancel();
    } else {
      _scheduleHide();
    }
  }

  KeyEventResult _key(KeyEvent e) {
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.escape ||
        !_portal.isShowing ||
        _held) {
      return KeyEventResult.ignored;
    }
    _declined = true;
    _dismiss(animate: true);
    return KeyEventResult.handled;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A page hidden mid-preview freezes its tickers; never leave a card
    // stranded over the page that replaced it.
    final visible = TickerMode.valuesOf(context).enabled;
    if (!visible) _dismiss(animate: false);
    if (visible &&
        !_announced &&
        widget.preview != null &&
        widget.align == PreviewAlign.center &&
        context.input.isTouch) {
      _announced = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) const HeldPreview(opened: false).dispatch(context);
      });
    }
  }

  // The hint that posters can be held was offered for this one.
  bool _announced = false;

  @override
  void didUpdateWidget(HoverPreview old) {
    super.didUpdateWidget(old);
    if (widget.preview == null) _dismiss(animate: false);
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    if (_shown == this) _shown = null;
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    // The tile is gone, so the page is told directly.
    if (_portal.isShowing) {
      _watcher?.onNotification?.call(const HoverPreviewVisibility(false));
    }
    _curve.dispose();
    _t.dispose();
    super.dispose();
  }

  bool _isMouse(PointerEvent e) => e.kind == PointerDeviceKind.mouse;

  // Counts wheel and trackpad scrolls anywhere. A clock would do, but
  // counting needs none, so it holds under test time too.
  static int _scrolls = 0;
  static bool _watchingScroll = false;

  /// Notes every wheel or trackpad scroll, wherever it lands.
  static void _watchScroll() {
    if (_watchingScroll) return;
    _watchingScroll = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
      if (e is PointerScrollEvent ||
          e is PointerPanZoomStartEvent ||
          e is PointerPanZoomUpdateEvent) {
        _scrolls++;
      }
    });
  }

  // Where the pointer began settling; null until it moves on the artwork.
  Offset? _settleFrom;

  // [_scrolls] when the wait began; any scroll since cancels it.
  int _scrollsAtSettle = 0;

  /// A containing list (or row) is still moving, e.g. from momentum, a
  /// fling or its paging arrows.
  bool _scrolling() {
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      if (scrollable.position.isScrollingNotifier.value) return true;
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
    return false;
  }

  // Entering alone never starts the wait: a list scrolling under a still
  // pointer also "enters" tiles. Only real movement ([_hoverTrigger]) does.
  void _enterTrigger(PointerEnterEvent e) {
    if (!_isMouse(e) || widget.preview == null) return;
    _watchScroll();
    _overTile = true;
    _hideTimer?.cancel();
    if (_portal.isShowing) _t.forward();
  }

  // On a control of the tile's own, which the card would cover.
  bool _onControl = false;

  void _overControl(bool over) {
    _onControl = over;
    if (over) _showTimer?.cancel();
  }

  void _hoverTrigger(PointerHoverEvent e) {
    if (!_isMouse(e) || widget.preview == null || _portal.isShowing) return;
    if (_declined || _onControl) return;
    _overTile = true;
    if (_scrolling()) {
      _showTimer?.cancel();
      _settleFrom = null;
      return;
    }
    final from = _settleFrom;
    if (from != null &&
        (e.position - from).distance <= HoverPreview.settleRadius) {
      return;
    }
    _settleFrom = e.position;
    _scrollsAtSettle = _scrolls;
    _showTimer?.cancel();
    _showTimer = Timer(HoverPreview.delay, _show);
  }

  void _exitTrigger(PointerExitEvent e) {
    _overTile = false;
    _declined = false;
    _settleFrom = null;
    _showTimer?.cancel();
    _scheduleHide();
  }

  void _enterPreview(PointerEnterEvent e) {
    _overPreview = true;
    _hideTimer?.cancel();
    _t.forward();
  }

  void _exitPreview(PointerExitEvent e) {
    _overPreview = false;
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_grace, () {
      if (!_overTile && !_overPreview && !_held) {
        _dismiss(animate: true);
      }
    });
  }

  void _show() {
    _settleFrom = null;
    if (!mounted || !_overTile || widget.preview == null) return;
    // A scroll during the wait means the pointer only happens to be here.
    if (_scrolls != _scrollsAtSettle || _scrolling()) return;
    if (_shown != this) {
      // Its menu is in use; a tile passed on the way to it waits.
      if (_shown?._held ?? false) return;
      _shown?._dismiss(animate: true);
    }
    _shown = this;
    _watcher = context
        .findAncestorWidgetOfExactType<
          NotificationListener<HoverPreviewVisibility>
        >();
    const HoverPreviewVisibility(true).dispatch(context);
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    _portal.show();
    if (reduceMotion(context)) {
      _t.value = 1;
    } else {
      _t.forward();
    }
  }

  void _dismiss({required bool animate}) {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    if (!_portal.isShowing) return;
    if (animate && mounted && !reduceMotion(context)) {
      _t.reverse();
    } else {
      _t.value = 0;
      _remove();
    }
  }

  bool _removalPending = false;

  void _remove() {
    // Dependency changes (including shutdown's TickerMode) run during build
    // and layout. OverlayPortal must be changed after that frame completes.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (!_removalPending) {
        _removalPending = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _removalPending = false;
          if (mounted && _t.isDismissed) _remove();
        });
      }
      return;
    }
    _overPreview = false;
    _held = false;
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    if (_portal.isShowing) {
      _portal.hide();
      const HoverPreviewVisibility(false).dispatch(context);
    }
    if (_shown == this) _shown = null;
  }

  Widget _overlay(BuildContext context, OverlayChildLayoutInfo info) {
    final anchor = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final width = math.min(
      widget.width ?? (anchor.width * 1.5).clamp(300.0, 400.0),
      info.overlaySize.width - PreviewLayout.margin * 2,
    );
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: PreviewLayout(anchor, width, widget.align),
        // Pointer-only and supplementary: the tile keeps focus and speech.
        child: ExcludeFocus(
          child: ExcludeSemantics(
            child: Listener(
              // Scrolling over the card is meant for the lists beneath it.
              onPointerSignal: (e) {
                if (e is! PointerScrollEvent) return;
                _dismiss(animate: false);
                _beneath.wheel(e);
              },
              onPointerPanZoomStart: (e) {
                _dismiss(animate: false);
                _beneath.panStart(e);
              },
              onPointerPanZoomUpdate: _beneath.panUpdate,
              onPointerPanZoomEnd: _beneath.panEnd,
              child: MouseRegion(
                onEnter: _enterPreview,
                onExit: _exitPreview,
                child: AnimatedBuilder(
                  animation: _curve,
                  // In a squat window a card taller than the room loses its
                  // trailing synopsis rather than overflowing; actions
                  // come first, so they stay visible.
                  child: UnconstrainedBox(
                    constrainedAxis: Axis.horizontal,
                    alignment: Alignment.topCenter,
                    clipBehavior: Clip.hardEdge,
                    child: PreviewHost(
                      onDone: () => _dismiss(animate: false),
                      onHeld: _hold,
                      child: Builder(
                        builder: widget.preview ?? (_) => const SizedBox(),
                      ),
                    ),
                  ),
                  builder: (context, child) {
                    final t = _curve.value;
                    return Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, (1 - t) * Space.s12),
                        child: Transform.scale(
                          scale: 0.95 + 0.05 * t,
                          child: child,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showSheet() {
    final preview = widget.preview;
    if (preview == null) return;
    HapticFeedback.selectionClick();
    if (context.input.isTouch) {
      const HeldPreview(opened: true).dispatch(context);
    }
    showPreviewSheet(context, preview: preview, maxWidth: widget.width ?? 400);
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.preview != null;
    final touch = context.input.isTouch && has;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _overlay,
      child: _TriggerScope(
        state: this,
        child: HoldAction(
          onHold: has ? _showSheet : null,
          child: touch
              ? GestureDetector(onLongPress: _showSheet, child: widget.child)
              : Semantics(
                  customSemanticsActions: {
                    if (has)
                      const CustomSemanticsAction(label: 'Preview and actions'):
                          _showSheet,
                  },
                  child: widget.child,
                ),
        ),
      ),
    );
  }
}

class _TriggerScope extends InheritedWidget {
  const _TriggerScope({required this.state, required super.child});

  final _HoverPreviewState state;

  @override
  bool updateShouldNotify(_TriggerScope old) => old.state != state;
}

/// Marks the part of a tile that opens its [HoverPreview], normally the
/// artwork, so resting on a title's text never does. Inert outside one.
class HoverPreviewTrigger extends StatelessWidget {
  const HoverPreviewTrigger({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = context.getInheritedWidgetOfExactType<_TriggerScope>()?.state;
    if (state == null) return child;
    return MouseRegion(
      onEnter: state._enterTrigger,
      onHover: state._hoverTrigger,
      onExit: state._exitTrigger,
      child: child,
    );
  }
}

/// A control on a tile's artwork, such as Play: resting on it leaves the
/// [HoverPreview] closed, so the card never covers what is about to be
/// pressed. Inert outside one.
class HoverPreviewControl extends StatelessWidget {
  const HoverPreviewControl({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = context.getInheritedWidgetOfExactType<_TriggerScope>()?.state;
    if (state == null) return child;
    return MouseRegion(
      onEnter: (_) => state._overControl(true),
      onExit: (_) => state._overControl(false),
      child: child,
    );
  }
}
