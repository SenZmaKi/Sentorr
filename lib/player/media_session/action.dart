/// Something the viewer did in the system's media controls.
sealed class MediaSessionAction {
  const MediaSessionAction();

  /// Null for a message this version does not know.
  static MediaSessionAction? parse(String name, Object? value) =>
      switch ((name, value)) {
        ('play', _) => const MediaSessionPlay(),
        ('pause', _) => const MediaSessionPause(),
        ('stop', _) => const MediaSessionStop(),
        ('next', _) => const MediaSessionNext(),
        ('previous', _) => const MediaSessionPrevious(),
        ('seek', final int position) => MediaSessionSeek(
          Duration(milliseconds: position),
        ),
        ('volume', final int level) => MediaSessionVolume(level.toDouble()),
        ('screenOn', _) => const MediaSessionScreenOn(),
        ('dismissed', _) => const MediaSessionDismissed(),
        _ => null,
      };
}

class MediaSessionPlay extends MediaSessionAction {
  const MediaSessionPlay();
}

class MediaSessionPause extends MediaSessionAction {
  const MediaSessionPause();
}

/// A headset or watch asked to end playback, wherever it is.
class MediaSessionStop extends MediaSessionAction {
  const MediaSessionStop();
}

class MediaSessionNext extends MediaSessionAction {
  const MediaSessionNext();
}

class MediaSessionPrevious extends MediaSessionAction {
  const MediaSessionPrevious();
}

class MediaSessionSeek extends MediaSessionAction {
  const MediaSessionSeek(this.position);
  final Duration position;
}

/// Only while another device plays. The system already shows [level], so
/// the next state must carry it, or the level the device settled on.
class MediaSessionVolume extends MediaSessionAction {
  const MediaSessionVolume(this.level);
  final double level;
}

/// The screen lit up while the controls show. The system may have frozen the
/// app until now, and a press is likely to follow.
class MediaSessionScreenOn extends MediaSessionAction {
  const MediaSessionScreenOn();
}

/// The app was swiped away, which has already ended the session. Playback
/// here should stop; another device's should go on.
class MediaSessionDismissed extends MediaSessionAction {
  const MediaSessionDismissed();
}
