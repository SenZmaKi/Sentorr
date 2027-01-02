import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../components/player_control.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'player_ui.dart';

/// The shapes the full player takes, from its own size (it is the window
/// when full) and the input mode:
/// - [compact]: a phone held upright; panels rise as bottom sheets.
/// - [short]: a phone on its side or a squat window; chrome slims.
/// - [regular]: tablets and desktop windows.
/// - [wide]: large monitors (≥ 1440).
///
/// From [compact] up panels are sidebars.
enum PlayerShape { compact, short, regular, wide }

/// Where an open panel (settings, episodes, torrents) sits.
enum PanelPlacement {
  /// Full width along the bottom edge, up to most of the height.
  bottomSheet,

  /// Full height along the trailing edge, over the picture, where the two would
  /// not fit side by side.
  sideSheet,

  /// A floating card above the bar's trailing end.
  floating,

  /// Full height beside the picture, which shrinks to make room, so the
  /// panel never covers what is playing.
  docked,
}

/// Everything about the player's chrome that depends on its size, so no
/// bar or panel compares raw widths itself.
@immutable
class PlayerLayout {
  PlayerLayout(Size size, this.input)
    : size = LayoutSize(size),
      shape = _shapeOf(LayoutSize(size));

  final LayoutSize size;
  final InputMode input;
  final PlayerShape shape;

  static PlayerShape _shapeOf(LayoutSize s) => s.compact
      ? PlayerShape.compact
      : s.short
      ? PlayerShape.short
      : s.large
      ? PlayerShape.wide
      : PlayerShape.regular;

  bool get compact => shape == PlayerShape.compact;
  bool get short => shape == PlayerShape.short;
  bool get wide => shape == PlayerShape.wide;

  /// Phones: bars inset less, panels become sheets, Up next stays hidden.
  bool get handheld => compact || short;

  bool get remote => input == InputMode.remote;

  /// Growing out of its docked card the player is at first too narrow for its
  /// heading and deck. A pointer's deck holds a volume control too, as far
  /// from Play as Details is.
  bool get hasBars => size.size.width >= (input.canHover ? 336 : 300);

  /// Under no width for the deck's transport and its groups side by side, they
  /// stack.
  bool get stacked => compact;

  PanelPlacement get panels => switch (shape) {
    PlayerShape.compact => PanelPlacement.bottomSheet,
    _ when size.size.width < _besideLeast => PanelPlacement.sideSheet,
    _ => PanelPlacement.docked,
  };

  /// Half of it is still a phone's width for the picture.
  static const _besideLeast = 720.0;

  /// The share of an upright phone a bottom sheet leaves clear.
  static const aboveSheet = 1 / 4;

  /// Reviews are for reading while watching, so the picture moves up clear of
  /// a sheet that would otherwise cover it.
  bool liftsPicture(PlayerUi ui) =>
      ui.panel == PlayerPanel.reviews && panels == PanelPlacement.bottomSheet;

  /// Sheets cover the bars' controls, so bars step aside while one is open, as
  /// they do where half a phone's screen has no room for them.
  bool get barsYieldToPanels =>
      remote ||
      handheld ||
      panels == PanelPlacement.bottomSheet ||
      panels == PanelPlacement.sideSheet;

  /// On a phone's side a panel's own controls take the place of its heading:
  /// what was just asked for needs no name, and its rows need the height.
  bool get panelsSkipHeadings => short;

  /// A pointer's settings float as a small card above the deck, given the
  /// height; elsewhere they are a sheet like any panel.
  bool settingsPopup(PlayerUi ui) =>
      ui.settingsPopup && !handheld && input == InputMode.pointer;

  /// Glyph size in the player's controls; their targets stay 48.
  double get icon => handheld ? PlayerMetrics.iconHandheld : PlayerMetrics.icon;

  /// The live torrent's stats in the heading: on a phone held upright they
  /// sit under the title, which needs the width; elsewhere they trail it,
  /// in the short form below expanded.
  bool get stackedStats => compact;
  bool get compactStats => !compact && !size.expanded;

  /// The near-end Up next card floats over the picture's corner; phones
  /// have no corner to spare, and the end screen offers next instead.
  bool get showUpNextCard => !handheld;

  /// A panel's width in a slot [available] wide. Sheets along the bottom
  /// take the full width; the others keep [preferred], side sheets leaving at
  /// least a third of the picture visible.
  double panelWidth(double preferred, double available) => switch (panels) {
    PanelPlacement.bottomSheet => available,
    PanelPlacement.sideSheet => preferred.clamp(0, available * 2 / 3),
    PanelPlacement.floating ||
    PanelPlacement.docked => preferred.clamp(0, available),
  };

  @override
  bool operator ==(Object other) =>
      other is PlayerLayout &&
      other.size == size &&
      other.input == input &&
      other.shape == shape &&
      // Sizes are equal by class, which these do not follow.
      other.panels == panels &&
      other.hasBars == hasBars;

  @override
  int get hashCode => Object.hash(size, input, shape, panels, hasBars);
}

/// Hands the player's [PlayerLayout] to its chrome, derived from the
/// player's own constraints.
class PlayerLayoutScope extends StatelessWidget {
  const PlayerLayoutScope({super.key, required this.child});

  final Widget child;

  static PlayerLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Scope>()?.layout ??
      PlayerLayout(MediaQuery.sizeOf(context), context.input);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final layout = PlayerLayout(box.biggest, context.input);
      return _Scope(
        layout: layout,
        child: PlayerIconSize(size: layout.icon, child: child),
      );
    },
  );
}

class _Scope extends InheritedWidget {
  const _Scope({required this.layout, required super.child});

  final PlayerLayout layout;

  @override
  bool updateShouldNotify(_Scope old) => old.layout != layout;
}

extension PlayerLayoutContext on BuildContext {
  PlayerLayout get playerLayout => PlayerLayoutScope.of(this);

  /// How far up what is offered over the picture sits: above the deck, and down
  /// at the edge while that is away. A pointer's stays put, as its hover
  /// preview would move with it.
  double get offerClearance {
    final ui = PlayerUiScope.of(this);
    final edge = math.max(
      clearOfEdges(Space.s24).bottom,
      MediaQuery.paddingOf(this).bottom + Space.s16,
    );
    return ui.controlsVisible || input == InputMode.pointer
        ? math.max(edge, ui.deckExtent + Space.s12)
        : edge;
  }
}

/// Which corner the docked player snaps to.
enum DockCorner {
  topLeft(left: true, top: true),
  topRight(left: false, top: true),
  bottomLeft(left: true, top: false),
  bottomRight(left: false, top: false);

  const DockCorner({required this.left, required this.top});

  static DockCorner of({required bool left, required bool top}) =>
      values.firstWhere((c) => c.left == left && c.top == top);

  final bool left;
  final bool top;
}

/// Where the docked player sits in a window of [size]: in [corner], clear
/// of the bottom navigation ([navExtent], measured) and of the system
/// [insets]. Phones get a smaller card, and a short window caps
/// it by height so it covers as little of the page as it can.
Rect dockedPlayerRect(
  Size size,
  EdgeInsets insets,
  double navExtent, {
  DockCorner corner = DockCorner.bottomRight,
}) {
  final screen = LayoutSize(size);
  final handheld = screen.compact || screen.short;
  final width = screen.compact
      ? (size.width * 0.45).clamp(_minHandheld, 260.0)
      : screen.short
      ? (size.height * 0.3 * 16 / 9).clamp(_minHandheld, 260.0)
      : (size.width * 0.28).clamp(260.0, 420.0);
  final height = width * 9 / 16;
  final margin = handheld ? Space.s12 : Space.s24;
  final bottom = margin + (navExtent > 0 ? navExtent : insets.bottom);
  return Rect.fromLTWH(
    corner.left
        ? margin + insets.left
        : size.width - width - margin - insets.right,
    corner.top ? margin + insets.top : size.height - height - bottom,
    width,
    height,
  );
}

/// Smallest docked card a phone gets: still a recognisable picture.
const _minHandheld = 160.0;
