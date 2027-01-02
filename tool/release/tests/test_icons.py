"""The committed pictures must be what the generator makes of the artwork."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[3]
PICTURES = {'.png', '.ico', '.webp'}
SOURCES = ('tool/generate_icons.py', 'assets/branding/sentorr-icon-source.png',
           'assets/branding/sentorr-icon-light-source.png')
# The generator fills in whichever of these exist.
PLATFORMS = ('android/app/src/main/res', 'windows/runner/resources',
             'macos/Runner/Assets.xcassets/AppIcon.appiconset')


def frames(path):
    with Image.open(path) as image:
        if path.suffix == '.ico':
            return {size: image.ico.getimage(size).convert('RGBA') for size in image.ico.sizes()}
        return {image.size: image.convert('RGBA')}


class IconTests(unittest.TestCase):
    def assertSamePicture(self, actual, expected):
        self.assertTrue(actual.is_file(), f'{actual} is not committed')
        actual_frames, expected_frames = frames(actual), frames(expected)
        self.assertEqual(actual_frames.keys(), expected_frames.keys(), actual)
        for size, picture in expected_frames.items():
            difference = ImageChops.difference(actual_frames[size], picture)
            # Resampling may round differently between processors.
            self.assertLessEqual(max(high for _, high in difference.getextrema()), 2,
                                 f'{actual} is stale; run tool/generate_icons.py')

    def test_committed_pictures_match_the_artwork(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in SOURCES:
                (root / relative).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / relative, root / relative)
            for app in ('', 'tool/codec_lab'):
                for platform in PLATFORMS:
                    if (ROOT / app / platform).exists():
                        (root / app / platform).mkdir(parents=True)
            subprocess.run([sys.executable, str(root / SOURCES[0])], check=True,
                           stdout=subprocess.DEVNULL)
            generated = [path for path in root.rglob('*') if path.suffix in PICTURES
                         and str(path.relative_to(root)) not in SOURCES]
            self.assertGreater(len(generated), 40)
            for path in generated:
                with self.subTest(path=str(path.relative_to(root))):
                    self.assertSamePicture(ROOT / path.relative_to(root), path)

    def test_website_shows_the_same_logo(self):
        for name in ('sentorr-icon.png', 'sentorr-icon-light.png'):
            self.assertSamePicture(ROOT / 'website/src/assets/images' / name,
                                   ROOT / 'assets/images' / name)


if __name__ == '__main__':
    unittest.main()
