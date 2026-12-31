/// What a device can ask of the one showing the picture. Every command
/// carries the session's epoch, and its id under [session], so one meant for
/// what played before is refused. All set a value rather than toggle or step
/// it, so a repeat or a race cannot do it twice.
abstract final class SessionCommand {
  /// The argument naming the session.
  static const session = 'session';

  static const play = 'session.play';
  static const pause = 'session.pause';

  /// `positionMs`.
  static const seek = 'session.seek';

  /// `speed`.
  static const speed = 'session.speed';

  /// `volume`, 0 to 200.
  static const volume = 'session.volume';

  /// `muted`. Answers with the `volume` it went to, which only the player
  /// remembers from before.
  static const mute = 'session.mute';

  /// `id` of an audio track.
  static const audio = 'session.audio';

  /// `id` of a caption track; also turns captions on.
  static const caption = 'session.caption';

  /// `on`.
  static const captions = 'session.captions';

  /// `ms`; positive is later.
  static const audioDelay = 'session.audioDelay';
  static const captionDelay = 'session.captionDelay';

  /// `item`, the id of one in the queue: an index could mean another by the
  /// time it arrives.
  static const jump = 'session.jump';

  /// Whatever follows, or once it is known. `after`, the id of the item it
  /// was asked from, so two devices pressing at once skip one item.
  static const next = 'session.next';
  static const retry = 'session.retry';
  static const retryNext = 'session.retryNext';
  static const close = 'session.close';
}
