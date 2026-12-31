import '../../../sync/places.dart';

/// Where playback is and how moving it goes, for the picker and its button
/// to show. Whoever moves playback supplies it.
class PlaceState {
  const PlaceState({this.current, this.preparing, this.failure});

  /// The id of the place playback is, or will start; null for this device.
  final String? current;

  /// The id of the chosen place, while playback goes on in [current].
  final String? preparing;

  /// The last place that could not take over, and a short sentence why.
  final ({String placeId, String reason})? failure;

  bool isCurrent(PlaybackPlace place) =>
      current == null ? place.isHere : place.id == current;
}
