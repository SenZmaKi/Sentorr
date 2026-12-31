import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../app/services.dart';
import '../../shared/persistence/json_file_store.dart';
import '../shared/theme/theme.dart';
import 'buttons.dart';
import 'motion.dart';

final _log = Logger('sentorr.preview_hint');

/// Sent by a poster whose preview opens with a long press: once when it
/// first shows, and when it was [opened].
class HeldPreview extends Notification {
  const HeldPreview({required this.opened});
  final bool opened;
}

/// Remembers on this device that the hint was shown or is not needed.
final previewHintStoreProvider = Provider<JsonFileStore>(
  (ref) => JsonFileStore(ref.watch(appPathsProvider).previewHintFile),
);

/// Says once, in a strip under [child] that covers nothing, that holding a
/// poster opens its preview: nothing else on a touch screen gives it away.
/// Never shown to someone who already found it.
class PreviewHintHost extends ConsumerStatefulWidget {
  const PreviewHintHost({
    super.key,
    required this.enabled,
    required this.child,
  });

  /// Off while something covers the pages, such as the player.
  final bool enabled;
  final Widget child;

  /// How long it stays, unless a screen reader or similar is in use.
  static const stay = Duration(seconds: 10);

  @override
  ConsumerState<PreviewHintHost> createState() => _PreviewHintHostState();
}

class _PreviewHintHostState extends ConsumerState<PreviewHintHost> {
  // Null until read from disk.
  bool? _done;
  bool _reading = false, _shown = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _onPreview(HeldPreview preview) {
    if (preview.opened) {
      unawaited(_finish());
    } else if (_done != true && !_shown && !_reading) {
      unawaited(_offer());
    }
    return true;
  }

  Future<void> _offer() async {
    if (_done == null) {
      _reading = true;
      try {
        final json = await ref.read(previewHintStoreProvider).read();
        _done ??= json?['done'] == true;
      } catch (error) {
        _log.info('No long press hint: its state is unreadable: $error');
        _done = true;
      }
      _reading = false;
    }
    if (!mounted || _done! || !widget.enabled) return;
    // A dialog, such as a first-run one, has the viewer's attention.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    setState(() => _shown = true);
    _done = true;
    unawaited(_save());
    if (!MediaQuery.accessibleNavigationOf(context)) {
      _timer = Timer(PreviewHintHost.stay, _hide);
    }
  }

  void _hide() {
    _timer?.cancel();
    if (mounted && _shown) setState(() => _shown = false);
  }

  Future<void> _finish() async {
    _hide();
    if (_done == true) return;
    _done = true;
    await _save();
  }

  Future<void> _save() async {
    try {
      await ref.read(previewHintStoreProvider).write({'done': true});
    } catch (error) {
      _log.info('The long press hint may show again: $error');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: NotificationListener<HeldPreview>(
          onNotification: _onPreview,
          child: widget.child,
        ),
      ),
      AnimatedSize(
        duration: reduceMotion(context) ? Duration.zero : Motion.reveal,
        curve: Motion.enter,
        alignment: Alignment.topCenter,
        child: _shown && widget.enabled
            ? _Hint(onDismiss: _hide)
            : const SizedBox(width: double.infinity),
      ),
    ],
  );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.onDismiss});
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: Space.s16, right: Space.s8),
    child: Row(
      spacing: Space.s12,
      children: [
        Icon(
          Icons.touch_app_outlined,
          size: IconSizes.control,
          color: context.colors.foregroundSecondary,
        ),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              'Hold a poster for a preview and more options',
              style: context.type.bodySmall.copyWith(
                color: context.colors.foregroundSecondary,
              ),
            ),
          ),
        ),
        SIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Dismiss',
          onPressed: onDismiss,
        ),
      ],
    ),
  );
}
