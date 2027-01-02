"""Decide what a Release run builds and everything that follows from its channel.

A pushed version tag releases the pubspec version: stable, or prerelease when it
has a suffix. Any other trigger builds a nightly, unless the newest nightly was
already built from this commit.
"""
import json
import os
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGES = 'https://senzmaki.github.io/Sentorr'
APPCASTS = {'stable': 'appcast.xml', 'prerelease': 'appcast-prerelease.xml',
            'nightly': 'appcast-nightly.xml'}
SEMVER = re.compile(r'\d+\.\d+\.\d+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?')


def channel_of(version):
    if '-nightly.' in version:
        return 'nightly'
    return 'prerelease' if '-' in version else 'stable'


def previous_tag(releases, channel):
    """The newest published release of this channel, for its changelog."""
    published = [r for r in releases
                 if not r['draft'] and channel_of(r['tag_name']) == channel]
    return max(published, key=lambda r: r['published_at'])['tag_name'] if published else ''


def metadata(*, pubspec, event, ref_name, repository, run, attempt, now, releases):
    found = re.search(r'^version:\s*([^\s+]+)', pubspec, re.MULTILINE)
    version = found[1] if found else ''
    if not SEMVER.fullmatch(version):
        raise SystemExit(f'pubspec version is not SemVer: {version!r}')
    if event == 'push':
        if ref_name != f'v{version}':
            raise SystemExit(f'Tag {ref_name} does not match pubspec version {version}')
        channel = channel_of(version)
        if channel == 'nightly':
            raise SystemExit('Nightlies are built by the schedule, not from tags')
    else:
        version = f"{version.split('-')[0]}-nightly.{run}.{attempt}"
        channel = 'nightly'
    appcast = APPCASTS[channel]
    return {
        'version': version,
        # Installers and Sparkle only accept a higher number. The time always
        # is one, where pubspec's would have to be raised by hand.
        'build_number': str(int(now)),
        'tag': f'v{version}',
        'channel': channel,
        'prerelease': str(channel != 'stable').lower(),
        'app_name': 'Sentorr Nightly' if channel == 'nightly' else 'Sentorr',
        'appcast_name': appcast,
        'feed_url': f'https://github.com/{repository}/releases/latest/download/{appcast}'
                    if channel == 'stable' else f'{PAGES}/{appcast}',
        'previous_tag': previous_tag(releases, channel),
    }


def gh(*arguments):
    return json.loads(subprocess.run(['gh', 'api', *arguments], check=True,
                                     text=True, stdout=subprocess.PIPE).stdout)


def main():
    env = os.environ
    repository = env['GITHUB_REPOSITORY']
    pages = gh('--paginate', '--slurp', f'repos/{repository}/releases?per_page=100')
    values = metadata(
        pubspec=(ROOT / 'pubspec.yaml').read_text(encoding='utf-8'),
        event=env['GITHUB_EVENT_NAME'], ref_name=env['GITHUB_REF_NAME'],
        repository=repository, run=env['GITHUB_RUN_NUMBER'],
        attempt=env['GITHUB_RUN_ATTEMPT'], now=time.time(),
        releases=[release for page in pages for release in page])
    release, previous = True, values['previous_tag']
    if values['channel'] == 'nightly' and previous:
        released = gh(f'repos/{repository}/commits/{previous}')['sha']
        release = released != env['GITHUB_SHA']
        if not release:
            print(f'{previous} was already built from this commit; skipping.')
    values['release'] = str(release).lower()
    lines = ''.join(f'{key}={value}\n' for key, value in values.items())
    print(lines, end='')
    with open(env['GITHUB_OUTPUT'], 'a', encoding='utf-8') as output:
        output.write(lines)


if __name__ == '__main__':
    main()
