import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/session.dart';
import '../../shared/player_view.dart';
import '../../shared/theme/theme.dart';
import 'player_layout.dart';

/// Room a page leaves after its end so its last rows can scroll clear of
/// the docked player; none while it is closed or full.
double miniPlayerClearance(BuildContext context, WidgetRef ref) {
  final docked = ref.watch(playerViewProvider) == PlayerView.mini;
  final open = ref.watch(playerSessionProvider.select((s) => s != null));
  if (!docked || !open) return 0;
  final card = dockedPlayerRect(MediaQuery.sizeOf(context), EdgeInsets.zero, 0);
  return card.height + Space.s24;
}
