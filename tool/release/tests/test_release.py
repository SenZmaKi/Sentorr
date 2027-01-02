"""Version, channel and update feed decisions; no network or secrets required."""
import hashlib
import io
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tool/release'))
import build_pages  # noqa: E402
import metadata  # noqa: E402
import published_feeds  # noqa: E402


def release(tag, day, draft=False):
    return {'tag_name': tag, 'draft': draft, 'published_at': None if draft else f'2027-01-{day:02}'}


RELEASES = [release('v1.1.0-nightly.9.1', 9, draft=True), release('v1.1.0-nightly.8.1', 8),
            release('v1.0.0', 5), release('v1.0.0-beta.1', 4), release('v1.0.0-nightly.3.1', 3)]


def decide(version='1.1.0', event='schedule', ref='master', releases=RELEASES):
    return metadata.metadata(
        pubspec=f'name: sentorr\nversion: {version}+1\n', event=event, ref_name=ref,
        repository='SenZmaKi/Sentorr', run='12', attempt='2', now=1800000000.9, releases=releases)


class MetadataTests(unittest.TestCase):
    def test_schedule_builds_a_nightly_of_the_base_version(self):
        for version in ('1.1.0', '1.1.0-beta.2'):
            values = decide(version)
            self.assertEqual(values['version'], '1.1.0-nightly.12.2')
            self.assertEqual(values['app_name'], 'Sentorr Nightly')
            self.assertEqual(values['prerelease'], 'true')
            self.assertEqual(values['feed_url'], 'https://senzmaki.github.io/Sentorr/appcast-nightly.xml')
            self.assertEqual(values['previous_tag'], 'v1.1.0-nightly.8.1')

    def test_stable_tag(self):
        values = decide(event='push', ref='v1.1.0')
        self.assertEqual((values['channel'], values['prerelease'], values['app_name']),
                         ('stable', 'false', 'Sentorr'))
        self.assertEqual(values['previous_tag'], 'v1.0.0')
        self.assertEqual(values['build_number'], '1800000000')
        plist = plistlib.loads((ROOT / 'macos/Runner/Info.plist').read_bytes())
        self.assertEqual(values['feed_url'], plist['SUFeedURL'])

    def test_first_stable_is_not_compared_with_a_nightly(self):
        self.assertEqual(decide(event='push', ref='v1.1.0', releases=RELEASES[3:])['previous_tag'], '')

    def test_prerelease_tag(self):
        values = decide('1.1.0-beta.2', event='push', ref='v1.1.0-beta.2')
        self.assertEqual((values['channel'], values['appcast_name'], values['previous_tag']),
                         ('prerelease', 'appcast-prerelease.xml', 'v1.0.0-beta.1'))

    def test_bad_tags_are_refused(self):
        for version, ref in (('1.1.0', 'v1.2.0'), ('1.1', 'v1.1'),
                             ('1.1.0-nightly.1', 'v1.1.0-nightly.1')):
            with self.subTest(ref=ref), self.assertRaises(SystemExit):
                decide(version, event='push', ref=ref)


class FeedTests(unittest.TestCase):
    def test_live_feeds_are_kept_and_unpublished_ones_skipped(self):
        def respond(url, timeout):
            if 'prerelease' in url:
                raise HTTPError(url, 404, 'Not Found', {}, None)
            return io.BytesIO(b'feed')
        with tempfile.TemporaryDirectory() as directory, \
             patch.object(published_feeds, 'urlopen', side_effect=respond):
            published_feeds.preserve(Path(directory), metadata.APPCASTS.values())
            self.assertEqual({path.name for path in Path(directory).iterdir()},
                             {'appcast.xml', 'appcast-nightly.xml'})

    def test_an_outage_stops_the_deployment_rather_than_dropping_feeds(self):
        error = HTTPError('https://example.com', 503, 'Unavailable', {}, None)
        with patch.object(published_feeds, 'urlopen', side_effect=error) as opened, \
             patch.object(published_feeds.time, 'sleep'), self.assertRaises(HTTPError):
            published_feeds.fetch('appcast.xml')
        self.assertEqual(opened.call_count, 4)

    def test_release_assets_are_described_and_checked(self):
        with tempfile.TemporaryDirectory() as directory:
            assets = Path(directory)
            for *_, name in build_pages.manifest_assets('1.1.0'):
                (assets / name).write_bytes(name.encode())
                digest = hashlib.sha256(name.encode()).hexdigest()
                (assets / f'{name}.sha256').write_text(f'{digest}  {name}\n')
            arguments = dict(version='1.1.0', build=7, channel='stable', tag='v1.1.0',
                             repository='SenZmaKi/Sentorr')
            artifacts = build_pages.describe(assets, **arguments)['artifacts']
            self.assertEqual(len(artifacts), 6)
            self.assertEqual(artifacts[0]['url'], 'https://github.com/SenZmaKi/Sentorr/'
                             'releases/download/v1.1.0/Sentorr-1.1.0-arm.apk')
            (assets / 'Sentorr-1.1.0-arm.apk').write_bytes(b'damaged')
            with self.assertRaises(SystemExit):
                build_pages.describe(assets, **arguments)

    def test_stable_also_reaches_prerelease_installs(self):
        for channel, expected in (('stable', {'appcast.xml', 'appcast-prerelease.xml'}),
                                  ('nightly', {'appcast-nightly.xml'})):
            with self.subTest(channel=channel), tempfile.TemporaryDirectory() as directory:
                site, assets = Path(directory) / 'site', Path(directory) / 'assets'
                site.mkdir(), assets.mkdir()
                (assets / metadata.APPCASTS[channel]).write_text('feed')
                build_pages.add_appcast(site, assets, channel)
                self.assertEqual({path.name for path in site.iterdir()}, expected)


if __name__ == '__main__':
    unittest.main()
