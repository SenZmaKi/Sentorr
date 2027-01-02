import 'dart:io';
import 'dart:math';

import '../shared/android_tv.dart';
import 'json.dart';
import 'playback_preferences.dart';
import 'subtitle_style.dart';
import 'video_compatibility.dart';
import 'video_formats.dart';

export 'subtitle_style.dart';
export 'video_compatibility.dart';
export 'video_formats.dart';

const _mb = 1024 * 1024;
const _gb = 1024 * _mb;

/// How streams buffer, and where their torrents are cached.
class StreamingSettings {
  const StreamingSettings({
    this.pauseOnFocusLoss = false,
    this.playback = const PlaybackPreferences(),
    this.videoCompatibility = const VideoCompatibility(),
    this.videoFormats = const VideoFormatOverrides(),
    this.videoTestOffered = false,
    this.resumeRewindSeconds = 5,
    this.captionsEnabled = false,
    this.subtitleLanguage = '',
    this.subtitleStyle = const SubtitleStyle(),
    this.subtitleRenderer = SubtitleRenderer.auto,
    this.audioLanguage = '',
    this.showRemainingTime = false,
    this.downloadAheadMinutes = 10,
    this.limitDownloadAhead = true,
    this.playbackResumeBufferSeconds = 2,
    this.playerForwardBufferMiB = 128,
    this.playerBackwardBufferMiB = 32,
    this.metadataTimeoutSeconds = 60,
    this.pieceTimeoutSeconds = 45,
    this.torrentDirectory,
    this.torrentBudgetBytes = defaultTorrentBudgetBytes,
  });

  /// Pause when leaving the app and resume when returning.
  final bool pauseOnFocusLoss;
  final PlaybackPreferences playback;

  /// Preferred video pipeline, scoped to this installation.
  final VideoCompatibility videoCompatibility;

  /// Formats that play with their own pipeline instead.
  final VideoFormatOverrides videoFormats;

  /// The compatibility test was offered, or run, on this installation.
  final bool videoTestOffered;

  /// A television always pauses: pressing Home there is leaving, and nothing
  /// outside the app could stop the sound.
  bool get pausesWhenAway => pauseOnFocusLoss || isAndroidTv;

  VideoCompatibility videoCompatibilityFor(VideoFormat? format) =>
      videoFormats[format] ?? videoCompatibility;

  /// Remembers [config] for [format], or for every video when it is unknown.
  StreamingSettings withVideoCompatibility(
    VideoFormat? format,
    VideoCompatibility config,
  ) => format == null
      ? copyWith(videoCompatibility: config)
      : copyWith(videoFormats: videoFormats.set(format, config));

  /// Seconds replayed when continuing media or restoring an open player.
  /// Zero disables the rewind, retaining the saved position.
  final int resumeRewindSeconds;

  Duration resumePosition(Duration position) {
    final start = position - Duration(seconds: resumeRewindSeconds);
    return start < Duration.zero ? Duration.zero : start;
  }

  /// Initial caption intent for each item without a saved override.
  final bool captionsEnabled;

  /// Preferred caption language; empty accepts any language.
  final String subtitleLanguage;

  /// How captions look on this screen; never handed to another device.
  final SubtitleStyle subtitleStyle;

  /// What draws captions on this device, where the video output allows it.
  final SubtitleRenderer subtitleRenderer;

  /// Preferred audio language; empty keeps the file default.
  final String audioLanguage;

  /// Show time left instead of elapsed time in the player clock.
  final bool showRemainingTime;

  static const defaultTorrentBudgetBytes = 10 * _gb;

  final int downloadAheadMinutes;
  final bool limitDownloadAhead;

  /// Playable seconds cached before a stream starts or resumes after a stall.
  final int playbackResumeBufferSeconds;

  final int playerForwardBufferMiB, playerBackwardBufferMiB;

  /// The most memory each may take: phones and TVs close an app using much.
  static final maxForwardBufferMiB = _mobile ? 256 : 1024;
  static final maxBackwardBufferMiB = _mobile ? 128 : 512;
  static final _mobile = Platform.isAndroid || Platform.isIOS;

  /// How long to wait for a magnet's metadata, then for any single piece.
  final int metadataTimeoutSeconds, pieceTimeoutSeconds;

  /// Where torrents are saved; null uses the app's own folder.
  final String? torrentDirectory;

  /// Space watched torrents may keep on disk, so watching again starts
  /// from what was downloaded; the least recently watched go first. Zero
  /// removes each one when playback ends.
  final int torrentBudgetBytes;

  StreamingSettings copyWith({
    bool? pauseOnFocusLoss,
    PlaybackPreferences? playback,
    VideoCompatibility? videoCompatibility,
    VideoFormatOverrides? videoFormats,
    bool? videoTestOffered,
    int? resumeRewindSeconds,
    bool? captionsEnabled,
    String? subtitleLanguage,
    SubtitleStyle? subtitleStyle,
    SubtitleRenderer? subtitleRenderer,
    String? audioLanguage,
    bool? showRemainingTime,
    int? downloadAheadMinutes,
    bool? limitDownloadAhead,
    int? playbackResumeBufferSeconds,
    int? playerForwardBufferMiB,
    int? playerBackwardBufferMiB,
    int? metadataTimeoutSeconds,
    int? pieceTimeoutSeconds,
    String? torrentDirectory,
    bool resetTorrentDirectory = false,
    int? torrentBudgetBytes,
  }) => StreamingSettings(
    pauseOnFocusLoss: pauseOnFocusLoss ?? this.pauseOnFocusLoss,
    playback: playback ?? this.playback,
    videoCompatibility: videoCompatibility ?? this.videoCompatibility,
    videoFormats: videoFormats ?? this.videoFormats,
    videoTestOffered: videoTestOffered ?? this.videoTestOffered,
    resumeRewindSeconds: resumeRewindSeconds ?? this.resumeRewindSeconds,
    captionsEnabled: captionsEnabled ?? this.captionsEnabled,
    subtitleLanguage: subtitleLanguage ?? this.subtitleLanguage,
    subtitleStyle: subtitleStyle ?? this.subtitleStyle,
    subtitleRenderer: subtitleRenderer ?? this.subtitleRenderer,
    audioLanguage: audioLanguage ?? this.audioLanguage,
    showRemainingTime: showRemainingTime ?? this.showRemainingTime,
    downloadAheadMinutes: downloadAheadMinutes ?? this.downloadAheadMinutes,
    limitDownloadAhead: limitDownloadAhead ?? this.limitDownloadAhead,
    playbackResumeBufferSeconds:
        playbackResumeBufferSeconds ?? this.playbackResumeBufferSeconds,
    playerForwardBufferMiB:
        playerForwardBufferMiB ?? this.playerForwardBufferMiB,
    playerBackwardBufferMiB:
        playerBackwardBufferMiB ?? this.playerBackwardBufferMiB,
    metadataTimeoutSeconds:
        metadataTimeoutSeconds ?? this.metadataTimeoutSeconds,
    pieceTimeoutSeconds: pieceTimeoutSeconds ?? this.pieceTimeoutSeconds,
    torrentDirectory: resetTorrentDirectory
        ? null
        : torrentDirectory ?? this.torrentDirectory,
    torrentBudgetBytes: torrentBudgetBytes ?? this.torrentBudgetBytes,
  );

  factory StreamingSettings.fromJson(Map<String, dynamic> json) {
    const d = StreamingSettings();
    final directory = json['torrentDirectory'];
    return StreamingSettings(
      playback: PlaybackPreferences.fromJson(json['playback']),
      videoCompatibility: VideoCompatibility.fromJson(
        json['videoCompatibility'],
      ),
      videoFormats: VideoFormatOverrides.fromJson(json['videoFormats']),
      videoTestOffered: json['videoTestOffered'] == true,
      resumeRewindSeconds: jsonInt(
        json['resumeRewindSeconds'],
        d.resumeRewindSeconds,
      ),
      captionsEnabled: json['captionsEnabled'] == true,
      subtitleLanguage: json['subtitleLanguage'] is String
          ? (json['subtitleLanguage'] as String).trim()
          : '',
      subtitleStyle: SubtitleStyle.fromJson(json['subtitleStyle']),
      subtitleRenderer: jsonEnum(
        SubtitleRenderer.values,
        json['subtitleRenderer'],
        d.subtitleRenderer,
      ),
      audioLanguage: json['audioLanguage'] is String
          ? (json['audioLanguage'] as String).trim()
          : '',
      showRemainingTime: json['showRemainingTime'] == true,
      pauseOnFocusLoss: json['pauseOnFocusLoss'] is bool
          ? json['pauseOnFocusLoss'] as bool
          : d.pauseOnFocusLoss,
      downloadAheadMinutes: jsonInt(json['downloadAheadMinutes'], 10, min: 1),
      limitDownloadAhead: json['limitDownloadAhead'] is bool
          ? json['limitDownloadAhead'] as bool
          : true,
      playbackResumeBufferSeconds: jsonInt(
        json['playbackResumeBufferSeconds'],
        d.playbackResumeBufferSeconds,
        min: 1,
        max: 60,
      ),
      playerForwardBufferMiB: min(
        jsonInt(
          json['playerForwardBufferMiB'],
          d.playerForwardBufferMiB,
          min: 1,
        ),
        maxForwardBufferMiB,
      ),
      playerBackwardBufferMiB: min(
        jsonInt(json['playerBackwardBufferMiB'], d.playerBackwardBufferMiB),
        maxBackwardBufferMiB,
      ),
      metadataTimeoutSeconds: jsonInt(
        json['metadataTimeoutSeconds'],
        d.metadataTimeoutSeconds,
        min: 1,
      ),
      pieceTimeoutSeconds: jsonInt(
        json['pieceTimeoutSeconds'],
        d.pieceTimeoutSeconds,
        min: 1,
      ),
      torrentDirectory: directory is String && directory.trim().isNotEmpty
          ? directory
          : null,
      torrentBudgetBytes: jsonInt(
        json['torrentBudgetBytes'],
        // Keeping no recent torrents, from before budgets, still keeps none.
        json['keepRecentTorrents'] == 0 ? 0 : d.torrentBudgetBytes,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'pauseOnFocusLoss': pauseOnFocusLoss,
    'playback': playback.toJson(),
    'videoCompatibility': videoCompatibility.toJson(),
    'videoFormats': videoFormats.toJson(),
    'videoTestOffered': videoTestOffered,
    'resumeRewindSeconds': resumeRewindSeconds,
    'captionsEnabled': captionsEnabled,
    'subtitleLanguage': subtitleLanguage,
    'subtitleStyle': subtitleStyle.toJson(),
    'subtitleRenderer': subtitleRenderer.name,
    'audioLanguage': audioLanguage,
    'showRemainingTime': showRemainingTime,
    'downloadAheadMinutes': downloadAheadMinutes,
    'limitDownloadAhead': limitDownloadAhead,
    'playbackResumeBufferSeconds': playbackResumeBufferSeconds,
    'playerForwardBufferMiB': playerForwardBufferMiB,
    'playerBackwardBufferMiB': playerBackwardBufferMiB,
    'metadataTimeoutSeconds': metadataTimeoutSeconds,
    'pieceTimeoutSeconds': pieceTimeoutSeconds,
    'torrentDirectory': torrentDirectory,
    'torrentBudgetBytes': torrentBudgetBytes,
  };
}
