import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'link/link.dart';

/// The open link to each device in reach, by device id. [LinkHub] says when
/// one opens; this also notices one closing.
final openLinksProvider = NotifierProvider<OpenLinks, Map<String, PeerLink>>(
  OpenLinks.new,
);

class OpenLinks extends Notifier<Map<String, PeerLink>> {
  late LinkHub _hub;

  @override
  Map<String, PeerLink> build() {
    _hub = ref.watch(linkHubProvider);
    final opened = _hub.opened.listen((link) {
      _follow(link);
      state = _open();
    });
    ref.onDispose(() => unawaited(opened.cancel()));
    final links = _open();
    links.values.forEach(_follow);
    return links;
  }

  void _follow(PeerLink link) => unawaited(
    link.closed.then((_) {
      if (ref.mounted) state = _open();
    }),
  );

  // A closed link can still be listed for a moment.
  Map<String, PeerLink> _open() => {
    for (final MapEntry(:key, :value) in _hub.links.entries)
      if (value.isOpen) key: value,
  };
}
