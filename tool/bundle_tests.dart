import 'dart:io';

/// Writes entrypoints that each run many test files in one process, since
/// starting a process per file costs more than most files' tests. Prints
/// what to pass to `flutter test`: the bundles, then the files left alone.
///
/// Widget and plain files never share a bundle: a widget test binding
/// answers every HTTP request with a 400, which plain tests may not expect.
/// Nor do files that load the app's fonts and ones that do not, as the fonts
/// stay loaded and change every layout after.
void main() {
  final out = Directory('build/test_bundles');
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);

  final files = [
    for (final f in Directory('test').listSync(recursive: true))
      if (f is File && f.path.endsWith('_test.dart')) f.path,
  ]..sort();
  final fonts = <String>[], widget = <String>[];
  final plain = <String>[], alone = <String>[];
  for (final path in files) {
    final source = File(path).readAsStringSync();
    if (_needsProcess(path, source)) {
      alone.add(path);
    } else if (source.contains('loadTvFonts')) {
      fonts.add(path);
    } else if (_usesBinding(path, {})) {
      widget.add(path);
    } else {
      plain.add(path);
    }
  }
  final bundles = [
    ..._write(out, 'fonts', fonts, 3),
    ..._write(out, 'widget', widget, 6),
    ..._write(out, 'plain', plain, 4),
  ];
  stdout.writeln([...bundles, ...alone].join('\n'));
}

/// Native engines keep process-wide state, and some files choose their own
/// binding or say they need a process with `// Runs alone`.
bool _needsProcess(String path, String source) =>
    path.contains('native') ||
    path.startsWith('test/integration/') ||
    source.contains('// Runs alone') ||
    RegExp(r'extends \w*(FlutterBinding|TestWidgetsFlutterBinding)')
        .hasMatch(source);

final _binding = RegExp(r'testWidgets\(|Binding\.ensureInitialized');
final _import = RegExp(r"import '(\.[^']+|[^':]+\.dart)'");

/// Whether [path], or a test helper it imports, sets up a widget binding.
bool _usesBinding(String path, Set<String> seen) {
  if (!seen.add(path)) return false;
  final source = File(path).readAsStringSync();
  if (_binding.hasMatch(source)) return true;
  return _import.allMatches(source).any((m) {
    final helper = File.fromUri(File(path).uri.resolve(m[1]!)).path;
    return File(helper).existsSync() && _usesBinding(helper, seen);
  });
}

List<String> _write(
  Directory out,
  String name,
  List<String> files,
  int count,
) => [
  for (var n = 0; n < count; n++)
    if ([for (var i = n; i < files.length; i += count) files[i]]
        case final share when share.isNotEmpty)
      (File(
        '${out.path}/${name}_${n}_test.dart',
      )..writeAsStringSync(_bundle(share))).path,
];

String _bundle(List<String> files) => [
  "import 'package:flutter_test/flutter_test.dart';",
  for (final (i, f) in files.indexed) "import '../../$f' as t$i;",
  'void main() {',
  for (final (i, f) in files.indexed) "  group('$f', t$i.main);",
  '}',
  '',
].join('\n');
