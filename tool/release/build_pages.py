"""Add the signed feeds to the built website in site/.

A deployment replaces everything on Pages, so each one carries the feeds already
live there. Given RELEASE_ASSETS, it also announces that release.
"""
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from metadata import APPCASTS
from published_feeds import fetch, preserve

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = 'update-manifest.json'


def dart(script, *arguments):
    subprocess.run(['dart', 'run', f'bin/{script}.dart', *map(str, arguments)],
                   cwd=ROOT / 'source-directory/signer', check=True)


def manifest_assets(version):
    """Everything that updates through the manifest; macOS has its appcast."""
    return [
        *(('android', arch, f'Sentorr-{version}-{arch}.apk')
          for arch in ('arm', 'arm64', 'x64')),
        ('linux', 'x64', f'Sentorr-{version}-x86_64.AppImage'),
        ('linux', 'arm64', f'Sentorr-{version}-aarch64.AppImage'),
        ('windows', 'x64', 'Sentorr-windows-x64-setup.exe'),
    ]


def check_checksum(asset):
    expected = Path(f'{asset}.sha256').read_text(encoding='utf-8').split()[0]
    with asset.open('rb') as file:
        actual = hashlib.file_digest(file, 'sha256').hexdigest()
    if actual != expected:
        raise SystemExit(f'{asset.name} does not match its checksum')


def describe(assets, *, version, build, channel, tag, repository):
    artifacts = []
    for platform, architecture, name in manifest_assets(version):
        check_checksum(assets / name)
        artifacts.append({
            'platform': platform, 'architecture': architecture,
            'localPath': str((assets / name).resolve()),
            'url': f'https://github.com/{repository}/releases/download/{tag}/{name}',
        })
    return {'version': version, 'build': build, 'channel': channel, 'mandatory': False,
            'notes': f'Sentorr {version}', 'artifacts': artifacts}


def add_appcast(site, assets, channel):
    appcast = assets / APPCASTS[channel]
    shutil.copyfile(appcast, site / appcast.name)
    if channel == 'stable':
        # Prerelease installs move on to the stable release that follows.
        shutil.copyfile(appcast, site / APPCASTS['prerelease'])


def main():
    env = os.environ
    site = ROOT / 'site'
    (site / '.nojekyll').touch()
    dart('sign', '--input', '../source_directory.payload.json',
         '--output', site / 'source-directory.json')
    preserve(site, APPCASTS.values())
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        payload = work / 'payload.json'
        live = fetch(MANIFEST)
        if live is None:
            shutil.copyfile(ROOT / 'update-manifest/update_manifest.payload.json', payload)
        else:
            (site / MANIFEST).write_bytes(live)
            # A successful response is no proof of a trusted signature.
            dart('verify', '--input', site / MANIFEST, '--output', payload, '--public-key',
                 (ROOT / 'update-manifest/public-key.txt').read_text().strip())
        if env.get('RELEASE_ASSETS'):
            assets = Path(env['RELEASE_ASSETS'])
            descriptor = work / 'release.json'
            descriptor.write_text(json.dumps(describe(
                assets, version=env['VERSION'], build=int(env['BUILD_NUMBER']),
                channel=env['RELEASE_CHANNEL'], tag=env['RELEASE_TAG'],
                repository=env['GITHUB_REPOSITORY'])))
            dart('build_update_feeds', '--release', descriptor, '--manifest', payload,
                 '--appcast', work / 'unused.xml')
            add_appcast(site, assets, env['RELEASE_CHANNEL'])
        elif live is not None:
            return
        dart('sign', '--input', payload, '--output', site / MANIFEST,
             '--private-key-environment', 'UPDATE_MANIFEST_PRIVATE_KEY')


if __name__ == '__main__':
    main()
