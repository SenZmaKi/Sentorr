import '../../player/models.dart';
import '../../player/playback_tracks.dart';
import '../item_codec.dart';
import '../live/topic.dart';
import 'shared_session.dart';

/// What a device plays; nothing while its player is closed. Keys that change
/// apart are apart, since only changed ones are sent.
final sessionTopic = LiveTopic<SharedSession>(
  'session',
  encode: _encode,
  decode: _decode,
);

/// The queue is most of a session and seldom changes; the publisher reuses
/// the text of a value it has seen.
final _items = Expando<List<Object?>>();

Map<String, dynamic> _encode(SharedSession s) => {
  'id': s.id,
  'profile': s.profileId,
  'epoch': s.epoch,
  'items': _items[s.items] ??= [for (final item in s.items) itemToJson(item)],
  'index': s.index,
  'kind': s.kind.name,
  'more': s.more,
  'status': s.status.name,
  'wanted': s.wanted,
  'problem': s.problem,
  'anchor': {
    'positionMs': s.anchor.position.inMilliseconds,
    'rate': s.anchor.rate,
    'atUs': s.anchor.at.inMicroseconds,
  },
  'durationMs': s.duration.inMilliseconds,
  // Finer than a seek bar's pixels, so a slow download is not a change.
  'buffered': [
    for (final span in s.buffered)
      [_thousandth(span.start), _thousandth(span.end)],
  ],
  'speed': s.speed,
  'volume': s.volume,
  'tracks': {
    'audio': [for (final t in s.tracks.audio) _track(t)],
    'playing': ?_maybeTrack(s.tracks.playing),
    'failed': ?s.tracks.failed,
    'captions': ?_maybeTrack(s.tracks.captions),
  },
  'captions': {
    'enabled': s.captions.enabled,
    'fileId': ?s.captions.fileId,
    'tracks': [
      for (final t in s.captions.tracks)
        {
          ..._track(t),
          if (t.file) 'file': true,
          'progress': ?t.progress,
          if (t.failed) 'failed': true,
        },
    ],
  },
  'delays': {
    'audioMs': s.delays.audio.inMilliseconds,
    'captionsMs': s.delays.captions.inMilliseconds,
    'remembered': s.delays.remembered,
  },
};

/// Null unless everything needed to control it is there.
SharedSession? _decode(Map<String, dynamic> json) {
  if (json case {
    'id': final String id,
    'epoch': final int epoch,
    'items': final List<dynamic> rawItems,
    'index': final int index,
    'status': final String rawStatus,
    'wanted': final bool wanted,
    'anchor': {
      'positionMs': final int position,
      'rate': final num rate,
      'atUs': final int at,
    },
    'durationMs': final int duration,
  }) {
    final items = [for (final i in rawItems) itemFromJson(i)];
    final status = _named(SessionStatus.values, rawStatus);
    // One missing item would make every index after it mean another.
    if (status == null ||
        items.contains(null) ||
        index < 0 ||
        index >= items.length ||
        position < 0 ||
        duration < 0 ||
        !rate.isFinite ||
        rate < 0) {
      return null;
    }
    return SharedSession(
      id: id,
      profileId: json['profile'] is String
          ? json['profile'] as String
          : SharedSession.defaultProfile,
      epoch: epoch,
      items: items.nonNulls.toList(),
      index: index,
      kind: _named(QueueKind.values, json['kind']) ?? QueueKind.recommendations,
      more: json['more'] == true,
      status: status,
      wanted: wanted,
      problem: json['problem'] is String ? json['problem'] as String : null,
      anchor: PositionAnchor(
        position: Duration(milliseconds: position),
        rate: rate.toDouble(),
        at: Duration(microseconds: at),
      ),
      duration: Duration(milliseconds: duration),
      buffered: [
        if (json['buffered'] case final List<dynamic> spans)
          for (final span in spans)
            if (span case [final num start, final num end]
                when start >= 0 && start < end && end <= 1)
              (start: start.toDouble(), end: end.toDouble()),
      ],
      speed: _number(json['speed'], 1),
      volume: _number(json['volume'], 100),
      tracks: _tracks(json['tracks']),
      captions: _captions(json['captions']),
      delays: switch (json['delays']) {
        {'audioMs': final int audio, 'captionsMs': final int captions} &&
            final d =>
          (
            audio: Duration(milliseconds: audio),
            captions: Duration(milliseconds: captions),
            remembered: d['remembered'] == true,
          ),
        _ => (audio: Duration.zero, captions: Duration.zero, remembered: false),
      },
    );
  }
  return null;
}

double _thousandth(double value) => (value * 1000).round() / 1000;

double _number(Object? value, double fallback) =>
    value is num && value.isFinite && value >= 0 ? value.toDouble() : fallback;

T? _named<T extends Enum>(List<T> values, Object? name) =>
    values.where((v) => v.name == name).firstOrNull;

Map<String, dynamic> _track(MediaTrack track) => {
  'id': track.id,
  'label': track.label,
};

Map<String, dynamic>? _maybeTrack(MediaTrack? track) =>
    track == null ? null : _track(track);

MediaTrack? _trackFrom(Object? json) => switch (json) {
  {'id': final String id, 'label': final String label} => MediaTrack(id, label),
  _ => null,
};

PlaybackTracks _tracks(Object? json) => json is! Map
    ? const PlaybackTracks()
    : PlaybackTracks(
        audio: [
          if (json['audio'] case final List<dynamic> audio)
            ...audio.map(_trackFrom).nonNulls,
        ],
        playing: _trackFrom(json['playing']),
        failed: json['failed'] is String ? json['failed'] as String : null,
        captions: _trackFrom(json['captions']),
      );

PlaybackCaptions _captions(Object? json) => json is! Map
    ? const PlaybackCaptions()
    : PlaybackCaptions(
        enabled: json['enabled'] == true,
        fileId: json['fileId'] is String ? json['fileId'] as String : null,
        tracks: [
          if (json['tracks'] case final List<dynamic> tracks)
            for (final t in tracks)
              if (_trackFrom(t) case final track?)
                CaptionTrack(
                  track.id,
                  track.label,
                  file: (t as Map)['file'] == true,
                  failed: t['failed'] == true,
                  progress: t['progress'] is num
                      ? (t['progress'] as num).toDouble()
                      : null,
                ),
        ],
      );
