import 'package:flutter/foundation.dart';

import '../settings/picture_settings.dart';
import '../settings/playback_preferences.dart';
import 'stream/stream_status.dart';

/// How the open video's picture is shown. The player page draws it; only
/// deinterlacing is mpv's to do, through [onDeinterlacing].
class PlaybackPicture extends ChangeNotifier {
  PlaybackPicture(
    this._status, {
    required this._titleId,
    this._settings = const PictureSettings(),
    this._save,
    this.onDeinterlacing,
  }) {
    _title = _titleId();
    _status.addListener(_statusChanged);
  }

  final ValueListenable<StreamStatus?> _status;
  final String? Function() _titleId;
  final void Function(PlaybackPreferences Function(PlaybackPreferences))? _save;
  final VoidCallback? onDeinterlacing;
  PictureSettings _settings;

  /// The last settings saved from here, which come back through [sync].
  PictureSettings? _saved;

  /// The title last told of, to notice another opening.
  String? _title;

  PictureSize get size => _settings.size;
  Deinterlacing get deinterlacing => _settings.deinterlacing;

  /// The movie or series showing; null before one opens.
  String? get titleId => _titleId();
  TitlePicture get title => _settings.titled(titleId);

  void setSize(PictureSize size) => _change((s) => s.copyWith(size: size));

  void setDeinterlacing(Deinterlacing value) {
    _change((s) => s.copyWith(deinterlacing: value));
    onDeinterlacing?.call();
  }

  void setAspect(PictureAspect aspect) =>
      _changeTitle((t) => t.copyWith(aspect: aspect));

  /// [zoom] is a percentage, kept within [TitlePicture]'s range.
  void setZoom(int zoom) => _changeTitle((t) => t.copyWith(zoom: zoom));

  void _changeTitle(TitlePicture Function(TitlePicture) change) {
    final id = titleId;
    if (id != null) _change((s) => s.withTitle(id, change(s.titled(id))));
  }

  void _change(PictureSettings Function(PictureSettings) change) {
    _settings = change(_settings);
    notifyListeners();
    _save?.call((p) => p.copyWith(picture: _saved = change(p.picture)));
  }

  /// Takes up settings changed elsewhere. A change made here arrives once it
  /// is saved, perhaps after a newer one, and is already showing.
  void sync(PictureSettings settings) {
    if (identical(settings, _saved)) return;
    final deinterlacing = _settings.deinterlacing;
    _settings = settings;
    notifyListeners();
    if (settings.deinterlacing != deinterlacing) onDeinterlacing?.call();
  }

  void _statusChanged() {
    final title = titleId;
    if (title == _title) return;
    _title = title;
    notifyListeners();
  }

  @override
  void dispose() {
    _status.removeListener(_statusChanged);
    super.dispose();
  }
}
