import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';

void main() {
  test('torrent settings survive a round trip and reject bad values', () {
    const settings = AppSettings(
      torrents: TorrentSettings(
        preferredResolution: 2160,
        languages: {'en'},
        reviewExactMatches: false,
        includeBatchCandidates: false,
      ),
    );
    final back = AppSettings.fromJson(settings.toJson()).torrents;
    expect(back.preferredResolution, 2160);
    expect(back.languages, {'en'});
    expect(back.reviewExactMatches, isFalse);
    expect(back.includeBatchCandidates, isFalse);
    final bad = TorrentSettings.fromJson({
      'preferredResolution': 999,
      'languages': [' ', 3],
    });
    expect(bad.preferredResolution, 1080);
    expect(bad.languages, isEmpty);
    expect(bad.reviewExactMatches, isTrue);
    expect(bad.countDownToPlay, isTrue);
    expect(DownloadPreferences.fromJson({}).countDown, isTrue);
  });
}
