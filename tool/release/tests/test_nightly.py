"""Nightly must look and install like a separate app from stable."""
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
RES = 'android/app/src/main/res/'
BANNERS = [RES + name for name in (
    'drawable-xhdpi/tv_banner_dark.png', 'drawable-xhdpi/tv_banner_light.png',
    'drawable-xhdpi/tv_banner_system.png', 'drawable-night-xhdpi/tv_banner_system.png')]


class NightlyReleaseTests(unittest.TestCase):
    def test_branding_generates_assets_in_scratch_checkout(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in ('tool/release/nightly_branding.py', 'tool/release/nightly_identity.py', 'tool/generate_icons.py',
                             'android/app/build.gradle.kts', 'linux/CMakeLists.txt', 'windows/runner/Runner.rc',
                             'macos/Runner/Configs/AppInfo.xcconfig',
                             'android/app/src/main/AndroidManifest.xml',
                             'linux/com.sentorr.sentorr.desktop', 'scripts/setup.iss',
                             'macos/Runner/Info.plist', 'assets/branding/sentorr-icon-source.png',
                             'assets/branding/sentorr-icon-light-source.png',
                             'assets/fonts/Inter-Medium.ttf',
                             'windows/runner/main.cpp', 'linux/runner/my_application.cc',
                             *BANNERS):
                destination = root / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / relative, destination)
            (root / 'windows/runner/resources').mkdir(parents=True)
            (root / 'macos/Runner/Assets.xcassets/AppIcon.appiconset').mkdir(parents=True)
            branding = runpy.run_path(str(root / 'tool/release/nightly_branding.py'))
            # The full badge, including its separation gap, must survive the
            # launcher's circular crop; square PNG bounds are insufficient.
            badge_mask = branding['disc'](
                1024, branding['BADGE_CENTER'],
                branding['BADGE_RADIUS'] + branding['BADGE_GAP'])
            launcher_mask = branding['disc'](1024, (512, 512), 511)
            from PIL import ImageChops
            self.assertIsNone(ImageChops.subtract(badge_mask, launcher_mask).getbbox())
            for asset in ('assets/images/tray-dark.png', 'assets/images/tray-template.png',
                          'assets/images/dock-light.png',
                          'assets/images/window-dark.ico', 'windows/runner/resources/app_icon.ico',
                          'android/app/src/main/res/mipmap-mdpi/ic_launcher.png',
                          'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png'):
                self.assertTrue((root / asset).is_file(), asset)
            self.assertIn('com.sentorr.sentorr.nightly', (root / 'android/app/build.gradle.kts').read_text())
            self.assertIn('com.sentorr.sentorr.nightly', (root / 'macos/Runner/Configs/AppInfo.xcconfig').read_text())
            self.assertIn('sentorr-nightly', (root / 'android/app/src/main/AndroidManifest.xml').read_text())
            self.assertIn('SentorrNightlyData', (root / 'scripts/setup.iss').read_text())
            self.assertNotIn('CA87E71C-663D-422E-930E-181CB50C0021', (root / 'scripts/setup.iss').read_text())
            self.assertIn('Sentorr Nightly', (root / 'macos/Runner/Info.plist').read_text())
            # Uninstalling must offer to remove the folder the app really uses:
            # path_provider's CompanyName\\ProductName, then the app's own.
            for checkout, data in ((ROOT, 'SentorrData'), (root, 'SentorrNightlyData')):
                resources = (checkout / 'windows/runner/Runner.rc').read_text()
                company, product = (re.search(rf'"{key}", "([^"]+)"', resources)[1]
                                    for key in ('CompanyName', 'ProductName'))
                self.assertIn(f'"{{userappdata}}\\{company}\\{product}\\{data}"',
                              (checkout / 'scripts/setup.iss').read_text())
            # A second run would draw a second moon.
            icon = (root / 'assets/branding/sentorr-icon-source.png').read_bytes()
            again = subprocess.run([sys.executable, str(root / 'tool/release/nightly_branding.py')],
                                   capture_output=True)
            self.assertNotEqual(again.returncode, 0)
            self.assertEqual((root / 'assets/branding/sentorr-icon-source.png').read_bytes(), icon)
            # Every picture of the app a viewer sees must tell the two apart.
            for asset in (*BANNERS, 'assets/images/sentorr-icon.png',
                          'assets/images/sentorr-icon-light.png',
                          'assets/images/intro/mark-dark.webp',
                          'assets/images/tray-template.png',
                          'linux/packaging/com.sentorr.sentorr.png',
                          RES + 'drawable-xhdpi/splash_icon_dark.png',
                          RES + 'drawable-mdpi/ic_notification.png',
                          RES + 'mipmap-mdpi/ic_launcher_light.png'):
                self.assertNotEqual((root / asset).read_bytes(),
                                    (ROOT / asset).read_bytes(), asset)


if __name__ == '__main__':
    unittest.main()
