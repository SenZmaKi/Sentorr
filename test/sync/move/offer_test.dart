import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/collections/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/settings/file_delays.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/sync/move/offer.dart';
import 'package:sentorr/sync/move/offer_reader.dart';
import 'package:sentorr/sync/move/play_on_request.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/fake_torrents.dart';

PlaybackItem _episode(int n) => PlaybackItem(
  title: ImdbTitle(id: 'ep$n', title: 'Episode $n'),
  series: ImdbTitle(id: 'tt1', title: 'Show'),
  season: 1 + n ~/ 10,
  episode: n % 10,
);

MoveOffer _offer({PlayQueue? queue, PlaybackItem? item}) => MoveOffer(
  media: PeerMedia(
    item: item ?? queue?.current ?? _episode(1),
    size: 10,
    name: 'a.mkv',
    release: fakeRelease(1),
    fileIndex: 0,
  ),
  anchor: const PositionAnchor(
    position: Duration(minutes: 3),
    rate: 1.25,
    at: Duration(seconds: 9),
  ),
  duration: const Duration(hours: 1),
  speed: 1.25,
  tracks: const ItemPlaybackPreferences(
    audio: TrackPreference('2', 'Japanese', 'jpn'),
    subtitle: TrackPreference(
      '-1',
      'Film.en',
      null,
      file: true,
      path: '/there/Film.en.srt',
    ),
    captionsEnabled: true,
  ),
  delays: const FileDelays(audio: Duration(milliseconds: 300)),
  picture: const TitlePicture(zoom: 120),
  queue: queue,
  caption: (data: 'Hello', title: 'Film.en'),
);

MoveOffer? _sent(MoveOffer offer, [Map<String, dynamic> change = const {}]) =>
    MoveOffer.fromJson({
      ...jsonDecode(jsonEncode(offer.toJson())) as Map<String, dynamic>,
      ...change,
    });

void main() {
  test('choices arrive; volume, sound and paths do not', () {
    final offer = _sent(_offer())!;
    const local = PlaybackPreferences(
      volume: 40,
      sound: SoundSettings(nightMode: true),
    );
    final file = PeerFile(
      Uri.parse('http://127.0.0.1/a'),
      'Phone',
      torrent: null,
    );
    final request = offer.request(file, const Duration(minutes: 4));
    final next = request.applyTo(local);
    expect(next.volume, 40);
    expect(next.sound, local.sound);
    expect(next.speed, 1.25);
    expect(next.items['ep1']!.audio!.title, 'Japanese');
    expect(next.items['ep1']!.subtitle!.title, 'Film.en');
    expect(next.items['ep1']!.subtitle!.path, isNull);
    expect(next.picture.titled('tt1').zoom, 120);
    expect(offer.caption!.data, 'Hello');
    expect(offer.anchor.positionAt(const Duration(seconds: 11)).inSeconds, 182);
    // A delay corrects the file it was set for only.
    expect(request.delays!.audio, const Duration(milliseconds: 300));
    expect(
      offer
          .request(const LocalFile('/x', fileKey: 'other:0'), Duration.zero)
          .delays,
      isNull,
    );
  });

  test('what cannot be played from is refused', () {
    final offer = _offer();
    for (final change in [
      {'speed': 0},
      {'media': null},
      {'durationMs': 0},
      {
        'anchor': {'positionMs': -1, 'rate': 1, 'atUs': 0},
      },
    ]) {
      expect(_sent(offer, change), isNull, reason: '$change');
    }
    expect(_sent(offer, {'queue': 4})!.queue, isNull);
  });

  test('the queue arrives on the same item, and a long one goes on', () {
    final queue = PlayQueue(
      items: [for (var i = 0; i < 150; i++) _episode(i)],
      index: 60,
      kind: QueueKind.episodes,
      nextSeason: 16,
      nextCursor: 'more',
    );
    final sent = _sent(_offer(queue: queue))!.queue!;
    expect(sent.current.id, 'ep60');
    expect(sent.next!.id, 'ep61');
    expect(sent.items, hasLength(100));
    // From the season it was cut in.
    expect(sent.nextSeason, sent.items.last.season);
    expect(sent.nextCursor, isNull);

    final short = _sent(
      _offer(
        queue: PlayQueue(
          items: [_episode(1), _episode(2)],
          index: 0,
          kind: QueueKind.episodes,
          nextSeason: 2,
          nextCursor: 'more',
        ),
      ),
    )!.queue!;
    expect((short.nextSeason, short.nextCursor), (2, 'more'));
  });

  test('a collection stays one', () {
    final films = [
      for (var i = 0; i < 3; i++) ImdbTitle(id: 'f$i', title: 'Film $i'),
    ];
    final queue = PlayQueue(
      items: [for (final t in films) PlaybackItem(title: t)],
      index: 1,
      kind: QueueKind.collection,
      collection: MovieCollection(
        id: 7,
        name: 'Films',
        titles: films,
        released: {'f0', 'f1', 'f2'},
      ),
    );
    final sent = _sent(_offer(queue: queue))!.queue!;
    expect(sent.collection!.after('f1').single.id, 'f2');
  });

  test('what to play elsewhere is asked for exactly', () {
    PlayOnRequest sent(PlayRequest request, [Duration? at]) =>
        PlayOnRequest.fromJson(
          jsonDecode(jsonEncode(PlayOnRequest('s', request, at: at).toJson()))
              as Map<String, dynamic>,
        );
    final episode = sent(requestFor(_episode(12)), const Duration(minutes: 5));
    expect(episode.at, const Duration(minutes: 5));
    final request = episode.request as PlayEpisode;
    expect((request.series.id, request.season), ('tt1', 2));
    final show = ImdbTitle(id: 'tt1', title: 'Show', canHaveEpisodes: true);
    final series = sent(PlayTitle(show, season: 3)).request as PlayTitle;
    expect((series.season, series.title.canHaveEpisodes), (3, true));
    expect(() => PlayOnRequest.fromJson(const {}), throwsFormatException);
  });

  group('captions', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('caption-'));
    tearDown(() => dir.delete(recursive: true));

    test('in another encoding still go along', () async {
      final file = File('${dir.path}/movie.srt')
        ..writeAsBytesSync([...'1\nCaf'.codeUnits, 0xe9, 10]);
      expect(await OfferReader.readCaption(file), contains('Caf'));
    });

    test('gone or too large are left behind', () async {
      final gone = File('${dir.path}/gone.srt');
      expect(await OfferReader.readCaption(gone), isNull);
      final big = File('${dir.path}/big.srt')
        ..writeAsBytesSync(List.filled(512 * 1024 + 1, 65));
      expect(await OfferReader.readCaption(big), isNull);
    });
  });
}
