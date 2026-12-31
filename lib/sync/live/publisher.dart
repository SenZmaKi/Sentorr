import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../shared/throttle.dart';
import '../link/dispatcher.dart';
import '../link/link.dart';
import 'topic.dart';

final _log = Logger('sentorr.sync.live');

final livePublisherProvider = Provider<LivePublisher>((ref) {
  final publisher = LivePublisher();
  ref.onDispose(publisher.dispose);
  return publisher;
});

/// Keeps every linked device up to date with this device's topics.
class LivePublisher implements LinkHandler {
  final _topics = <String, _Topic>{};
  final _links = <PeerLink, Map<String, _Sent>>{};

  /// Starts publishing [topic]. One publisher per topic at a time.
  LivePublication<T> publish<T extends Object>(LiveTopic<T> topic, [T? value]) {
    if (_topics.containsKey(topic.name)) {
      throw StateError('${topic.name} is already published');
    }
    late final _Topic held;
    held = _Topic(Throttle(topic.interval, () => _flush(topic.name, held)));
    _topics[topic.name] = held;
    return LivePublication._(this, topic, held)..update(value);
  }

  void _unpublish(String name, _Topic topic) {
    if (_topics[name] != topic) return;
    topic
      ..throttle.cancel()
      ..value = null;
    _flush(name, topic);
    _topics.remove(name);
  }

  /// Whether any device needed something.
  bool _flush(String name, _Topic topic) {
    var sent = false;
    for (final link in [..._links.keys]) {
      if (_send(link, name, topic.value)) sent = true;
    }
    return sent;
  }

  /// Sends what [link] lacks of [value], or all of it for a [snapshot].
  bool _send(
    PeerLink link,
    String name,
    _Fields? value, {
    bool snapshot = false,
  }) {
    final topics = _links[link];
    if (topics == null) return false;
    final last = topics[name];
    final before = last?.value;
    final whole =
        snapshot || last == null || (before == null) != (value == null);
    final changes = whole || before == null || value == null
        ? value?.json
        : value.since(before);
    if (!whole && (changes == null || changes.isEmpty)) return false;
    final sequence = (last?.sequence ?? 0) + 1;
    topics[name] = (sequence: sequence, value: value);
    link.send(
      LiveMessage(
        topic: name,
        sequence: sequence,
        snapshot: whole,
        data: changes,
      ),
    );
    return true;
  }

  @override
  void linkOpened(PeerLink link) {
    _links[link] = {};
    for (final MapEntry(:key, :value) in _topics.entries) {
      _send(link, key, value.value);
    }
  }

  @override
  void linkMessage(PeerLink link, LinkMessage message) {
    if (message is! LiveRequest) return;
    final name = message.topic;
    // An ended topic still answers, or its follower would wait forever.
    if (!_topics.containsKey(name) && _links[link]?[name] == null) {
      _log.info('${link.deviceId} asked for unknown topic $name');
      return;
    }
    _send(link, name, _topics[name]?.value, snapshot: true);
  }

  @override
  void linkClosed(PeerLink link) => _links.remove(link);

  void dispose() {
    for (final topic in _topics.values) {
      topic.throttle.cancel();
    }
    _topics.clear();
    _links.clear();
  }
}

/// This device's side of a topic.
class LivePublication<T extends Object> {
  LivePublication._(this._publisher, this._topic, this._held);

  final LivePublisher _publisher;
  final LiveTopic<T> _topic;
  final _Topic _held;

  /// Null when there is nothing, e.g. nothing plays.
  void update(T? value) {
    if (_publisher._topics[_topic.name] != _held) return;
    _held.value = value == null
        ? null
        : _Fields(_topic.encode(value), _held.value);
    _held.throttle();
  }

  /// Followers see nothing at once, and the topic can be published again.
  void close() => _publisher._unpublish(_topic.name, _held);
}

class _Topic {
  _Topic(this.throttle);
  final Throttle throttle;
  _Fields? value;
}

typedef _Sent = ({int sequence, _Fields? value});

/// A value's top-level keys as JSON text, which compares by content and
/// cannot change under us.
class _Fields {
  _Fields(this._source, _Fields? before)
    : _text = {
        for (final MapEntry(:key, :value) in _source.entries)
          if (value != null)
            key: value is List && identical(value, before?._source[key])
                ? before!._text[key]!
                : jsonEncode(value),
      };

  /// To tell a list encoded before, and spare a long one's encoding.
  final Map<String, dynamic> _source;
  final Map<String, String> _text;

  late final Map<String, dynamic> json = _text.map(
    (key, text) => MapEntry(key, jsonDecode(text)),
  );

  Map<String, dynamic> since(_Fields before) => {
    for (final MapEntry(:key, value: text) in _text.entries)
      if (before._text[key] != text) key: json[key],
    for (final key in before._text.keys)
      if (!_text.containsKey(key)) key: null,
  };
}
