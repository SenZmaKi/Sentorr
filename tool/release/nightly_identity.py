"""Separate native nightly application identity in the CI checkout."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def replace(relative, before, after):
    path = ROOT / relative
    text = path.read_text(encoding='utf-8')
    if before not in text or after in text:
        raise ValueError(f'{relative}: not an unbranded checkout; expected {before}')
    path.write_text(text.replace(before, after), encoding='utf-8')


replace('android/app/build.gradle.kts', 'applicationId = "com.sentorr.sentorr"',
        'applicationId = "com.sentorr.sentorr.nightly"')
# Classes and launcher aliases remain in the Kotlin namespace.
manifest = 'android/app/src/main/AndroidManifest.xml'
for name in ('MainActivity', 'ReturnActivity', 'LauncherDark', 'LauncherLight'):
    replace(manifest, f'".{name}"', f'"com.sentorr.sentorr.{name}"')
replace(manifest, 'android:scheme="sentorr"', 'android:scheme="sentorr-nightly"')
replace('macos/Runner/Configs/AppInfo.xcconfig',
        'PRODUCT_BUNDLE_IDENTIFIER = com.sentorr.sentorr',
        'PRODUCT_BUNDLE_IDENTIFIER = com.sentorr.sentorr.nightly')
replace('linux/CMakeLists.txt', 'set(APPLICATION_ID "com.sentorr.sentorr")',
        'set(APPLICATION_ID "com.sentorr.sentorr.nightly")')
replace('linux/com.sentorr.sentorr.desktop', 'Icon=com.sentorr.sentorr',
        'Icon=com.sentorr.sentorr.nightly')
replace('scripts/setup.iss', 'AppId={{CA87E71C-663D-422E-930E-181CB50C0021}',
        'AppId={{BBFCAD87-C1F7-4713-8C8A-5B345B8904C9}')
replace('windows/runner/Runner.rc', '"CompanyName", "com.sentorr"',
        '"CompanyName", "com.sentorr.sentorr.nightly"')
for field in ('FileDescription', 'ProductName'):
    replace('windows/runner/Runner.rc', f'"{field}", "Sentorr"',
            f'"{field}", "Sentorr Nightly"')
# Shown until the app sets its own title.
replace('windows/runner/main.cpp', 'L"Sentorr"', 'L"Sentorr Nightly"')
replace('linux/runner/my_application.cc', '"Sentorr"', '"Sentorr Nightly"')
replace('scripts/setup.iss',
        r'"{userappdata}\com.sentorr\Sentorr\SentorrData"',
        r'"{userappdata}\com.sentorr.sentorr.nightly\Sentorr Nightly\SentorrNightlyData"')

# The displayed name. Product and executable paths stay, as packaging uses them.
replace(manifest, 'android:label="Sentorr"', 'android:label="Sentorr Nightly"')
replace('linux/com.sentorr.sentorr.desktop', 'Name=Sentorr', 'Name=Sentorr Nightly')
replace('scripts/setup.iss', '#define AppName "Sentorr"', '#define AppName "Sentorr Nightly"')
replace('macos/Runner/Info.plist',
        '<key>CFBundleName</key>\n\t<string>$(PRODUCT_NAME)</string>',
        '<key>CFBundleName</key>\n\t<string>Sentorr Nightly</string>')
