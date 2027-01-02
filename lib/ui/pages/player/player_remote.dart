import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../player/models.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'remote_focus.dart';
import 'remote_media_keys.dart';
import 'remote_scope.dart';
import 'remote_scrub.dart';

/// The full player with a TV remote. While the picture itself has focus,
/// Left and Right scrub, Select plays or pauses and Up and Down call up the
/// controls; among the controls, focus moves as anywhere in the app. Focus is
/// always on something visible: it goes back to the picture as the controls
/// hide, and to what opened a panel as that closes.
class PlayerRemote {
  PlayerRemote({
    required this.actions,
    required this.picture,
    required this.isFull,
    required this.isPlayable,
  }) {
    ui
      ..remote = true
      ..inUse = (() => isFull() && !_inFront)
      ..addListener(_uiChanged);
    HardwareKeyboard.instance.addHandler(_heard);
    focus.settle();
  }

  final PlayerActions actions;

  /// The player's own focus, around everything in it.
  final FocusNode picture;

  /// Whether the player fills the app, rather than being docked.
  final bool Function() isFull;

  /// Whether there is a picture to watch once the controls are gone, rather
  /// than one still opening, failed or over.
  final bool Function() isPlayable;

  PlayerUi get ui => actions.ui;

  late final scrub = RemoteScrub(
    position: () => actions.controls.position.value,
    duration: () => actions.controls.duration.value,
    seeking: () => actions.controls.buffering.value,
    onSeek: (to) {
      unawaited(actions.controls.seek(to));
      if (_inPassing) ui.wake(briefly: true);
    },
  );
  late final _media = RemoteMediaKeys(actions, scrub: scrubBy);

  late final focus = RemoteFocus(
    picture: picture,
    isOpen: () =>
        isFull() && _inFront && ui.panel == PlayerPanel.none && !ui.covered,
    controlsShown: () => ui.controlsVisible,
    hasPicture: actions.local != null,
  );

  /// What is offered over the picture now; see [RemotePrompt].
  RemoteOffer? offer;

  /// The scrub began on a bare picture, which it goes back to.
  bool _inPassing = false;
  PlayerPanel _panel = PlayerPanel.none;

  void dispose() {
    ui
      ..inUse = null
      ..removeListener(_uiChanged);
    HardwareKeyboard.instance.removeHandler(_heard);
    scrub.dispose();
    focus.dispose();
  }

  /// Focus is on the bare picture and nothing is under way, so something
  /// offered over it may have it.
  bool get idle =>
      picture.hasPrimaryFocus &&
      isFull() &&
      _inFront &&
      !scrub.active &&
      ui.panel == PlayerPanel.none &&
      !ui.covered;

  /// No dialog or menu is over the player.
  bool get _inFront {
    final context = picture.context;
    return context != null &&
        context.mounted &&
        (ModalRoute.of(context)?.isCurrent ?? true);
  }

  /// Sees every key first, wherever focus is: media keys act on the player
  /// from anywhere, docked or not, and any press keeps the controls up.
  bool _heard(KeyEvent event) {
    if (_media.handle(event)) return true;
    if (event is! KeyUpEvent &&
        !_leavesAlone.contains(event.logicalKey) &&
        isFull() &&
        ui.controlsVisible) {
      ui.wake();
    }
    return false;
  }

  /// Keys that are not about the controls. Android tells of Back both as a
  /// key and as a pop; only the pop counts, and it must find things as they
  /// were.
  static final _leavesAlone = {
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.browserBack,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.audioVolumeUp,
    LogicalKeyboardKey.audioVolumeDown,
    LogicalKeyboardKey.audioVolumeMute,
  };

  static final _select = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.gameButtonA,
  };

  /// Answers a key nothing in the player took. Null for those a keyboard
  /// may have a shortcut for.
  KeyEventResult? key(KeyEvent event) {
    final key = event.logicalKey;
    final sideways = switch (key) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    final down = key == LogicalKeyboardKey.arrowDown;
    final vertical = down || key == LogicalKeyboardKey.arrowUp;
    final select = _select.contains(key);
    if (_leavesAlone.contains(key) && key != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (sideways == 0 && !vertical && !select) return null;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // What stands over the picture has the presses, and keeps focus.
    if (ui.panel != PlayerPanel.none || ui.covered) {
      return KeyEventResult.ignored;
    }
    final repeat = event is KeyRepeatEvent;
    final onPicture = picture.hasPrimaryFocus;
    final onOffer = !ui.controlsVisible && (offer?.hasFocus ?? false);
    if (sideways != 0) {
      if (scrub.active ||
          onPicture ||
          focus.seekBar.hasPrimaryFocus ||
          (onOffer && !offer!.leadsOn(sideways))) {
        scrubBy(sideways, repeat: repeat);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (select) {
      if (repeat) return KeyEventResult.handled;
      if (scrub.active) {
        scrub.commit();
      } else if (onPicture) {
        actions.togglePlay();
        showControls();
      } else if (focus.seekBar.hasPrimaryFocus) {
        actions.togglePlay();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    // Moving off the seek bar settles for where it is.
    scrub.commit();
    if (onPicture ||
        onOffer ||
        (down && _inPassing && focus.seekBar.hasFocus)) {
      if (!repeat) showControls(resume: true);
      return KeyEventResult.handled;
    }
    if (down && focus.buttons.hasFocus) {
      if (!repeat && _hasEpisodes) ui.toggle(PlayerPanel.queue);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether Down leads on from the buttons, to a season or a collection. What
  /// is merely recommended after a film opens only from its own button.
  bool get _hasEpisodes =>
      focus.at(RemoteSpot.episodes) != null &&
      actions.controls.session.value?.queue?.kind != QueueKind.recommendations;

  /// Moves along the timeline, which shows with where that would lead.
  void scrubBy(int direction, {bool repeat = false}) {
    if (!isFull()) {
      scrub.press(direction, repeat: repeat);
      return;
    }
    if (ui.covered && !isPlayable()) return;
    if (!scrub.active && !focus.seekBar.hasFocus) {
      _inPassing = !ui.controlsVisible;
    }
    if (!scrub.press(direction, repeat: repeat)) return showControls();
    if (!scrub.active) return;
    ui.wake();
    focus.to(() => focus.seekBar);
  }

  /// Calls up the controls with Play focused, or with [resume] the one they
  /// were left on.
  void showControls({bool resume = false}) {
    _inPassing = false;
    ui.wake();
    focus.to(
      () => (resume ? focus.lastUsed : null) ?? focus.at(RemoteSpot.play),
    );
  }

  /// Closes the panel something was picked from, to watch it.
  void watch() {
    _panel = PlayerPanel.none;
    ui.closePanel();
    focus.to(() => picture);
  }

  /// One press of Back: what is innermost closes, and only with nothing
  /// left does the player close.
  Future<void> back() async {
    if (scrub.active) {
      scrub.cancel();
      if (_inPassing) ui.putAway();
      return;
    }
    if (ui.settingsBack()) return;
    if (ui.panel != PlayerPanel.none) return ui.closePanel();
    if (ui.statsVisible) return ui.toggleStats();
    if (ui.covered) return actions.leave();
    if (isPlayable()) {
      if (ui.controlsVisible) return ui.putAway();
      if (offer case final offer? when offer.hasFocus) return offer.decline();
    }
    // Not docked, as elsewhere: the card would cover the page, and is out of
    // a remote's way.
    await actions.leave();
  }

  void _uiChanged() {
    final before = _panel;
    _panel = ui.panel;
    if (before != PlayerPanel.none && _panel == PlayerPanel.none) {
      final spot = switch (before) {
        PlayerPanel.settings => RemoteSpot.settings,
        PlayerPanel.torrents => RemoteSpot.torrents,
        _ => RemoteSpot.episodes,
      };
      focus.to(() => focus.at(spot) ?? focus.at(RemoteSpot.play));
    }
    focus.settle();
  }
}
