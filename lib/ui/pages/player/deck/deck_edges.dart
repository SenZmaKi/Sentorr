import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../player_layout.dart';

/// What the deck and the heading above it keep clear of: a television's
/// overscan, a phone's cut-out and rounded corners.
EdgeInsets deckEdges(BuildContext context) {
  final least = context.clearOfEdges(
    context.playerLayout.compact ? Space.s16 : Space.s24,
  );
  final system = MediaQuery.paddingOf(context);
  return EdgeInsets.fromLTRB(
    math.max(least.left, system.left + Space.s8),
    math.max(context.clearOfEdges(Space.s12).top, system.top + Space.s8),
    math.max(least.right, system.right + Space.s8),
    math.max(context.clearOfEdges(Space.s12).bottom, system.bottom + Space.s8),
  );
}
