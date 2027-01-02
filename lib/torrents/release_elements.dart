import 'package:anitomy_dart/anitomy_dart.dart';
import 'package:logging/logging.dart';

final _log = Logger('sentorr.torrents.names');

/// What Anitomy reads from a release or file name.
Elements releaseElements(String name) {
  final parser = Anitomy()..options.parseEpisodeTitle = false;
  try {
    parser.parse(name);
  } on RangeError catch (error) {
    // Anitomy 1.0.1 runs off the end looking for a title in names that are all
    // tags, e.g. "English (SDH)". It has read seasons and episodes by then.
    _log.info('Read only part of the name "$name": $error');
  }
  return parser.elements;
}
