import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../../library/notifier.dart';
import '../../player/engine.dart';
import '../../player/playback_controls.dart';
import '../../player/stream/stream_status.dart';
import '../../player/stream/subtitles.dart';
import '../../player/track_selection.dart';
import '../../settings/playback_preferences.dart';
import '../file_version.dart';
import '../link/link.dart';
import '../payload.dart';
import '../session/shared_session.dart';
import '../shared_library.dart';
import '../shared_streams.dart';
import 'commands.dart';
import 'offer.dart';

final _log = Logger('sentorr.sync.move');

final offerReaderProvider = Provider<OfferReader>(OfferReader.new);

/// Reads what plays here for another device to go on with.
class OfferReader {
  OfferReader(this._ref);
  final Ref _ref;

  /// A move without captions is better than none: they must leave room for the
  /// rest in one message of a megabyte.
  static const _captionLimit = 512 * 1024, _limit = 960 * 1024;

  /// Throws a [MoveProblem] when nothing can go on from it.
  Future<MoveOffer> offer(PlaybackControls controls) async {
    final engine = controls.local!.engine, session = controls.session.value!;
    final item = session.current, status = engine.streaming.status.value;
    if (item == null ||
        engine.streaming.item?.id != item.id ||
        status?.stage != StreamStage.streaming ||
        controls.duration.value <= Duration.zero) {
      throw const MoveProblem('That has not loaded yet. Try again.');
    }
    final from = engine.streaming.peerFile?.origin;
    final media = from?.media ?? await _media(item.id, status!);
    if (media == null) {
      throw const MoveProblem('This video cannot be shared.');
    }
    final caption = await _caption(engine);
    final queue = session.queue!;
    final running = controls.running.value && !controls.buffering.value;
    final tracks = ItemPlaybackPreferences(
      audio: await _audio(engine),
      captionsEnabled: engine.streaming.subtitles.enabled,
      subtitle: _subtitle(engine.streaming.subtitles),
    );
    MoveOffer build(MoveCaption? caption, PositionAnchor anchor) => MoveOffer(
      media: media,
      holder: from?.deviceId,
      anchor: anchor,
      duration: controls.duration.value,
      speed: controls.speed.value,
      tracks: tracks,
      delays: engine.delay.current,
      picture: engine.picture.title,
      // A queue still being built is built again there.
      queue: session.resolving && queue.items.length == 1 ? null : queue,
      caption: caption,
    );
    // Last, as it goes stale.
    final offer = build(
      caption,
      PositionAnchor(
        position: await position(controls),
        rate: running ? controls.speed.value : 0,
        at: _ref.read(linkHubProvider).now,
      ),
    );
    if (caption == null) return offer;
    final size = utf8.encode(jsonEncode(offer.toJson())).length;
    if (size <= _limit) return offer;
    _log.info('Moving without captions: they would make it $size bytes');
    return build(null, offer.anchor);
  }

  /// Where it is to the frame, which what the player last said may not be.
  Future<Duration> position(PlaybackControls controls) async {
    final native = controls.local?.engine.player.platform;
    if (native is NativePlayer) {
      try {
        final seconds = double.tryParse(
          await native
              .getProperty('time-pos')
              .timeout(const Duration(milliseconds: 300)),
        );
        if (seconds != null && seconds >= 0) {
          return Duration(microseconds: (seconds * 1e6).round());
        }
      } on Object catch (error) {
        _log.info('Using the last known position: $error');
      }
    }
    return controls.position.value;
  }

  Future<PeerMedia?> _media(String id, StreamStatus status) async {
    if (status.localFile == null) {
      final stream = _ref.read(sharedStreamsProvider)[id];
      return stream?.candidate.release.infoHash ==
              status.torrent?.release.infoHash
          ? stream?.offer
          : null;
    }
    final entry = _ref.read(libraryProvider.notifier).entry(id);
    if (entry == null || sharedFile(_ref, id) == null) return null;
    final stat = await File(entry.path).stat();
    return stat.type == FileSystemEntityType.file
        ? PeerMedia.of(
            entry,
            stat.size,
            version: downloadFileVersion(entry, stat.size),
          )
        : null;
  }

  Future<TrackPreference> _audio(PlaybackEngine engine) async {
    final native = engine.player.platform;
    final reported = engine.state.track.audio;
    final audio =
        await resolveAudioSelection(
          reported,
          engine.state.tracks.audio,
          readNativeId: () async => native is NativePlayer
              ? await native
                    .getProperty('aid')
                    .timeout(const Duration(milliseconds: 500))
              : null,
        ) ??
        reported;
    return TrackPreference(audio.id, audio.title, audio.language);
  }

  TrackPreference? _subtitle(PlaybackSubtitles captions) {
    if (captions.selected case final sidecar?) {
      return TrackPreference(
        '${sidecar.file.index}',
        sidecar.label,
        null,
        file: true,
      );
    }
    final track = captions.embeddedTrack;
    if (track == null) return null;
    final external = track.uri || track.data;
    return TrackPreference(
      external ? 'external' : track.id,
      track.title,
      track.language,
      file: external,
    );
  }

  /// Captions the video does not have itself.
  Future<MoveCaption?> _caption(PlaybackEngine engine) async {
    final captions = engine.streaming.subtitles;
    final track = captions.embeddedTrack, sidecar = captions.selected;
    String? data;
    if (sidecar?.path case final path?) {
      data = await readCaption(File(path));
    } else if (track?.data == true) {
      data = track!.id;
    } else if (track?.uri == true) {
      final uri = Uri.tryParse(track!.id);
      if (uri != null && (uri.scheme == 'file' || uri.scheme.isEmpty)) {
        data = await readCaption(
          uri.scheme == 'file' ? File.fromUri(uri) : File(track.id),
        );
      }
    }
    if (data == null) return null;
    if (data.length > _captionLimit) {
      _log.info('Moving without captions: ${data.length} characters');
      return null;
    }
    return (data: data, title: sidecar?.label ?? track?.title);
  }

  /// Null when the file is gone, unreadable or too large. Subtitle files are
  /// often not UTF-8, so bytes that are not are replaced.
  @visibleForTesting
  static Future<String?> readCaption(File file) async {
    try {
      final size = await file.length();
      if (size > _captionLimit) {
        _log.info('Moving without captions: $size bytes is over the limit');
        return null;
      }
      return utf8.decode(await file.readAsBytes(), allowMalformed: true);
    } on FileSystemException catch (error) {
      _log.info('Moving without captions: ${error.message} (${error.path})');
      return null;
    }
  }
}
