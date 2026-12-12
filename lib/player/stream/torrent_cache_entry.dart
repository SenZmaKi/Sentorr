part of 'torrent_cache.dart';

/// A kept torrent in the index: where it is and when it was last watched.
class _Entry {
  const _Entry(
    this.hash,
    this.root,
    this.usedAt,
    this.items, {
    this.sharedDirectory,
  });
  final String hash, root;
  final DateTime usedAt;
  final Map<String, ReusableTorrent> items;

  final String? sharedDirectory;
  bool get shared => sharedDirectory != null;
  Directory get directory =>
      Directory(sharedDirectory ?? path.join(root, hash));

  static _Entry? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final hash = json['hash'], root = json['root'];
    final usedAt = json['usedAt'];
    final at = usedAt is String ? DateTime.tryParse(usedAt) : null;
    if (hash is! String || root is! String || at == null) return null;
    // Only plain hash names, so a bad index can never point at other files.
    if (!RegExp(r'^([0-9a-f]{40}|[0-9a-f]{64})$').hasMatch(hash)) return null;
    final shared = json['sharedDirectory'];
    if (shared != null && (shared is! String || !path.isAbsolute(shared))) {
      return null;
    }
    final items = json['items'];
    return _Entry(hash, root, at, {
      if (items is Map<String, dynamic>)
        for (final entry in items.entries)
          if (_item(entry.key, entry.value) case final torrent?)
            if (torrent.release.infoHash.toLowerCase() == hash)
              entry.key: torrent,
    }, sharedDirectory: shared as String?);
  }

  /// A malformed item drops only that item, keeping the folder accounted.
  static ReusableTorrent? _item(String id, Object? json) {
    try {
      return ReusableTorrent.fromJson(json, itemId: id);
    } on Object catch (error) {
      _log.warning('Skipping a malformed kept torrent item $id: $error');
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'hash': hash,
    'root': root,
    if (sharedDirectory != null) 'sharedDirectory': sharedDirectory,
    'usedAt': usedAt.toUtc().toIso8601String(),
    if (items.isNotEmpty)
      'items': items.map((id, torrent) => MapEntry(id, torrent.toJson())),
  };
}
