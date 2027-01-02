import '../../../shared/theme/theme.dart';
import 'deck_group.dart';

/// The deck's controls that give way when there is no room, most wanted
/// first.
enum DeckOption {
  /// Phones only, where turning the picture matters most.
  rotate,
  fullscreen,
  torrents,
  reviews,
  popOut,
}

/// Which of [available] fit in [width] beside [fixed] controls that always
/// show; the rest go to More, which is there anyway with [more]. [split] says
/// whether there is room to set them in two groups.
///
/// Counts in full-size controls: what a finger's smaller ones save is left as
/// space, not filled with more of them.
({Set<DeckOption> shown, List<DeckOption> overflow, bool split}) fitDeck({
  required double width,
  required int fixed,
  required Set<DeckOption> available,
  bool more = false,
}) {
  final wanted = [...DeckOption.values.where(available.contains)];
  final slots = (width - DeckGroup.ends) ~/ PlayerMetrics.control - fixed;
  final all = !more && wanted.length <= slots;
  final room = (all ? slots : slots - 1).clamp(0, wanted.length);
  final shown = {...wanted.take(room)};
  final used = fixed + shown.length + (all ? 0 : 1);
  return (
    shown: shown,
    overflow: [...wanted.skip(room)],
    split: used * PlayerMetrics.control + DeckGroup.ends * 2 + deckGap <= width,
  );
}

/// Between the groups, and what stands beside them.
const deckGap = Space.s12;
