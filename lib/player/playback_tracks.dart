/// An audio or caption track, named for the viewer.
class MediaTrack {
  const MediaTrack(this.id, this.label);

  /// Tells it from the file's others, and means nothing beyond that.
  final String id;
  final String label;
}

/// The audio tracks of the open file, and what really plays and shows, which
/// can differ from what was asked for.
class PlaybackTracks {
  const PlaybackTracks({
    this.audio = const [],
    this.playing,
    this.failed,
    this.captions,
  });

  final List<MediaTrack> audio;

  /// The audio track heard; null when there is none or it is not known yet.
  final MediaTrack? playing;

  /// The id of the viewer's last choice, when the player refused it.
  final String? failed;

  /// The caption track the player has selected, even while captions are off.
  final MediaTrack? captions;
}

/// A caption track inside the video, or in a [file] of its own that may
/// still be downloading.
class CaptionTrack extends MediaTrack {
  const CaptionTrack(
    super.id,
    super.label, {
    this.file = false,
    this.progress,
    this.failed = false,
  });

  final bool file, failed;

  /// How much of it is here; null once all of it is.
  final double? progress;

  bool get ready => progress == null && !failed;
  String get status => failed
      ? 'Unavailable'
      : ready
      ? 'Ready'
      : 'Downloading ${(progress! * 100).floor()}%';
}

/// The captions there are, and what the viewer wants of them.
class PlaybackCaptions {
  const PlaybackCaptions({
    this.enabled = false,
    this.tracks = const [],
    this.fileId,
  });

  /// Can be on while a file has no captions.
  final bool enabled;
  final List<CaptionTrack> tracks;

  /// The file chosen; null when captions come from inside the video.
  final String? fileId;

  CaptionTrack? get file => tracks.where((t) => t.id == fileId).firstOrNull;

  bool get available => tracks.isNotEmpty;
  int get usable => tracks.where((t) => !t.failed).length;

  /// Pending files count, so their progress shows on a captions button that
  /// is on.
  bool get active => enabled && usable > 0;
  String get status => !enabled ? 'Off' : file?.status ?? 'On';
}

/// How far sound and captions are shifted against the picture; positive is
/// later. [remembered] when they come back the next time the file plays.
typedef PlaybackDelays = ({Duration audio, Duration captions, bool remembered});
