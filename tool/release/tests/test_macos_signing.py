"""Exercise the release signing scripts with a disposable identity and app."""
import base64
import os
import plistlib
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


@unittest.skipUnless(sys.platform == 'darwin', 'requires macOS codesign and Keychain')
class MacOSSigningTests(unittest.TestCase):
    def run_command(self, *args, env=None):
        result = subprocess.run(args, env=env, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_import_sign_and_package_with_stable_identity(self):
        original = shlex.split(self.run_command('security', 'list-keychains', '-d', 'user'))
        with tempfile.TemporaryDirectory(prefix='sentorr-signing-test-') as directory:
            root = Path(directory)
            keychain = root / 'codesign.keychain-db'
            try:
                config = root / 'openssl.cnf'
                config.write_text(
                    '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n'
                    '[dn]\nCN=Sentorr Signing Test\n'
                    '[ext]\nbasicConstraints=critical,CA:false\n'
                    'keyUsage=critical,digitalSignature\nextendedKeyUsage=codeSigning\n'
                )
                self.run_command(
                    'openssl', 'req', '-new', '-x509', '-newkey', 'rsa:2048',
                    '-nodes', '-days', '1', '-config', str(config),
                    '-keyout', str(root / 'key.pem'), '-out', str(root / 'cert.pem'),
                )
                self.run_command(
                    'openssl', 'pkcs12', '-export', '-legacy',
                    '-inkey', str(root / 'key.pem'), '-in', str(root / 'cert.pem'),
                    '-out', str(root / 'identity.p12'), '-passout', 'pass:test-only',
                )
                env = dict(
                    os.environ, RUNNER_TEMP=directory, GITHUB_ENV=str(root / 'env'),
                    MACOS_CODESIGN_CERTIFICATE_PASSWORD='test-only',
                    MACOS_CODESIGN_CERTIFICATE_BASE64=base64.b64encode(
                        (root / 'identity.p12').read_bytes()).decode(),
                )
                self.run_command('sh', str(ROOT / 'macos/scripts/import_signing_certificate.sh'), env=env)
                search = shlex.split(self.run_command('security', 'list-keychains', '-d', 'user'))
                self.assertIn(keychain.resolve(), [Path(path).resolve() for path in search])
                self.assertTrue(set(original).issubset(search))
                env.update(line.split('=', 1) for line in (root / 'env').read_text().splitlines())

                app = root / 'Test.app'
                contents = app / 'Contents'
                (contents / 'MacOS').mkdir(parents=True)
                (contents / 'Resources').mkdir()
                (contents / 'Info.plist').write_bytes(plistlib.dumps({
                    'CFBundleIdentifier': 'com.sentorr.signing-test',
                    'CFBundleExecutable': 'Test', 'CFBundlePackageType': 'APPL',
                }))
                shutil.copyfile('/usr/bin/true', contents / 'MacOS/Test')
                (contents / 'MacOS/Test').chmod(0o755)
                requirements = []
                for revision in ('first', 'second'):
                    # Flutter produces an ad-hoc bundle before release signing.
                    (contents / 'Resources/revision.txt').write_text(revision)
                    self.run_command('codesign', '--force', '--sign', '-', str(app))
                    self.run_command('sh', str(ROOT / 'macos/scripts/sign_app.sh'), str(app), env=env)
                    requirements.append(self.run_command('codesign', '-d', '-r', '-', str(app)))
                self.assertEqual(requirements[0], requirements[1])
                self.assertIn(f'certificate leaf = H"{env["MACOS_CODESIGN_IDENTITY"].lower()}"', requirements[0])

                archive = root / 'app.zip'
                self.run_command('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(app), str(archive))
                self.run_command('ditto', '-x', '-k', str(archive), str(root / 'extracted'))
                self.run_command('sh', str(ROOT / 'macos/scripts/verify_app_signature.sh'), str(root / 'extracted/Test.app'))
            finally:
                self.run_command('security', 'list-keychains', '-d', 'user', '-s', *original)
                if keychain.exists():
                    self.run_command('security', 'delete-keychain', str(keychain))


if __name__ == '__main__':
    unittest.main()
