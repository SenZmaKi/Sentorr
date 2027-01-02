# Nightly releases

The Release workflow builds the default branch daily at 02:57 UTC (05:57 in
Nairobi), when GitHub gets to it, unless the newest nightly already has that
commit. **Run workflow** also builds a nightly from the selected branch.

To release stable, set `version` in `pubspec.yaml` and push the matching
`v<version>` tag. A suffix such as `-beta.1` makes it a prerelease instead.
`tool/release/metadata.py` decides the channel, version, names and feed for
every job. Build numbers are always the time of the release, so updates install
without raising pubspec's `+N`, which releases ignore.

Order: metadata, CI checks, platform builds, publish on GitHub, then deploy the
update feeds. Feeds come last so they never offer a file that isn't there yet.
If only that job fails, rerun it: the next nightly skips an unchanged commit.

Shared steps live in `.github/actions/`: `setup-app` (the Flutter version for
every workflow, and nightly branding) and `build-pages` (website and signed
feeds, through `tool/release/build_pages.py`). A release fails if a build secret
is missing. The signed manifest keeps the last five releases per channel.

Nightlies reuse the existing platform matrix, native libraries, signing secrets,
checksums and quality checks. Each run publishes an immutable prerelease tagged
`v<base version>-nightly.<run number>.<attempt>` and is never GitHub's latest
stable release.

The CI checkout gets a crescent badge on launcher, splash, tray, Dock and window
icons in both themes. Launcher/display names read **Sentorr Nightly**. The
source artwork and stable builds keep their existing branding.

Nightlies use the `nightly` update channel and `appcast-nightly.xml`. Other
channels' appcasts survive release and configuration deployments. Non-macOS
nightly clients select only nightly entries in the signed update manifest.

Nightly and stable are separate applications. Android uses
`com.sentorr.sentorr.nightly` (the Kotlin namespace stays unchanged), macOS has a
separate bundle identifier and packaged `Sentorr Nightly.app`, Windows uses a
separate installer AppId and install directory, and Linux uses a separate GTK
application/desktop identifier. The CI identity script runs before building;
`UPDATE_CHANNEL=nightly` also selects independent data/download folders,
credential keys. Both channels share the same validated Drive backup. Existing stable identifiers remain
unchanged. There is no automatic copy of stable data or pairing credentials.

Both channels remain discoverable through `_sentorr._tcp`. Nightly device names
are labelled, and each installation gets its own pairing identity. Explicitly
paired installations can sync, copy and stream when their formats match.
See [sync compatibility](sync/ARCHITECTURE.md#compatibility-before-exchange).
Drive snapshots use `sentorr-backup.json` across both channels. Previously
separate `sentorr-nightly-backup.json` snapshots are validated, merged and
consolidated into the shared name. Compatibility follows declared data formats,
not the app version or channel. Unsupported snapshots block synchronization
without overwriting them. Each installation signs in independently.
Windows remains unsigned; macOS is self-signed (see [signing keys](signing-keys.md)).

The download page has in-page Stable/Nightly tabs. The selected tab is kept in
`?channel=stable` or `?channel=nightly` without reloading; a bare `/download`
(or an unknown channel) opens Nightly until the first stable release. Both tabs query
GitHub for published release assets, preserving processor selection when
switching channels. Failed lookups leave downloads disabled and direct visitors
to the release list. Without JavaScript, stable links and a nightly-release link
remain available.

For a local Nightly debug run, use `./tool/run-nightly.sh` (additional Flutter
arguments are forwarded). It applies the same native identity and moon-badged
artwork as CI in `.dart_tool/nightly-run`, using an isolated Python environment
with Pillow. The first run installs Pillow and builds its own Flutter cache.
The native bundle identifier matches installed Nightly, so macOS uses its existing
Nightly sandbox and viewing history. Close the installed Nightly before running
this build, since both use the same data. Dart sources and local packages are
linked to the original checkout for hot reload; rerun the script after changing
native files, assets or dependencies. Stable source artwork and native identity
remain untouched.

Local validation: `npm run check` and `npm run build` in `website/`,
`flutter test test/updates`, and the release tests, which CI also runs:
`python -m unittest discover -s tool/release/tests` after
`pip install -r tool/release/requirements.txt`. They fail when a committed icon
no longer matches the artwork; `python tool/generate_icons.py` fixes that.

Download asset/channel regressions: `node --experimental-strip-types --test
website/test/release-channel.test.mjs`.
