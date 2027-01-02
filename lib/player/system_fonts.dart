import 'dart:ffi';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:media_kit/ffi/ffi.dart';
import 'package:path/path.dart' as p;

final _log = Logger('sentorr.player.subtitles');

/// Shows libass the fonts Android has, which it cannot find by itself, for
/// the scripts the app's own font lacks. Before the first player, as
/// fontconfig reads this when subtitles first need a font. [directory] keeps
/// the configuration and what fontconfig learned about the fonts.
Future<void> shareSystemFonts(Directory directory, {String? locale}) async {
  if (!Platform.isAndroid) return;
  try {
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, 'fonts.conf'));
    final config = fontConfiguration(
      cache: directory.path,
      locale: locale ?? Platform.localeName,
    );
    if (!file.existsSync() || await file.readAsString() != config) {
      await file.writeAsString(config, flush: true);
    }
    _setEnvironment('FONTCONFIG_FILE', file.path);
  } on Object catch (error, stack) {
    _log.warning('Could not share the system fonts', error, stack);
  }
}

/// A fontconfig file for Android's fonts. Han characters look different in
/// each language that uses them, and a file seldom says which it is in, so
/// [locale] goes first.
String fontConfiguration({required String cache, required String locale}) {
  final han = ['JP', 'SC', 'TC', 'KR'];
  final own = switch (locale.toLowerCase().replaceAll('-', '_')) {
    final l when l.startsWith('ko') => 'KR',
    final l
        when l.startsWith('zh') &&
            (l.contains('hant') || l.contains('tw') || l.contains('hk')) =>
      'TC',
    final l when l.startsWith('zh') => 'SC',
    _ => 'JP',
  };
  final families = [
    'Roboto',
    for (final region in {own, ...han}) 'Noto Sans CJK $region',
  ];
  // Serif and emoji fonts would otherwise answer for characters too.
  return '''
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <dir>/system/fonts</dir>
  <cachedir>${_escape(cache)}</cachedir>
  <selectfont>
    <rejectfont><glob>*Emoji*</glob></rejectfont>
    <rejectfont><glob>*Serif*</glob></rejectfont>
  </selectfont>
  <alias>
    <family>sans-serif</family>
    <prefer>
${[for (final f in families) '      <family>$f</family>'].join('\n')}
    </prefer>
  </alias>
</fontconfig>
''';
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// Dart can read the process's environment but not change it.
void _setEnvironment(String name, String value) {
  final set = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
        int Function(Pointer<Utf8>, Pointer<Utf8>, int)
      >('setenv');
  using((arena) {
    final result = set(
      name.toNativeUtf8(allocator: arena),
      value.toNativeUtf8(allocator: arena),
      1,
    );
    if (result != 0) throw StateError('setenv $name failed');
  });
}
