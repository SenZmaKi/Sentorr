import 'dart:io';

/// HTTP metadata cache for APIBay and older saved releases without URLs.
Uri torrentCacheUrl(String hash) =>
    Uri.parse('https://itorrents.org/torrent/${hash.toUpperCase()}.torrent');

/// Resolve a provider's metadata link without accepting scripts or magnets.
/// A name can still resolve to a private address; [publicHost] checks that
/// before each request.
Uri? torrentHttpUrl(Object? value, Uri endpoint) {
  if (value is! String || value.trim().isEmpty) return null;
  final relative = Uri.tryParse(value.trim());
  if (relative == null) return null;
  final uri = endpoint.resolveUri(relative);
  return (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          (uri.host == endpoint.host || !_localHost(uri.host))
      ? uri
      : null;
}

typedef HostLookup = Future<List<InternetAddress>> Function(String host);

/// Whether [host] names only public addresses, resolving it with [lookup],
/// so a provider link or redirect cannot reach the viewer's own network.
/// A name that does not resolve fails closed.
Future<bool> publicHost(
  String host, {
  HostLookup lookup = InternetAddress.lookup,
}) async {
  if (_localHost(host)) return false;
  if (InternetAddress.tryParse(host) != null) return true;
  final List<InternetAddress> addresses;
  try {
    addresses = await lookup(host);
  } on SocketException {
    return false;
  }
  return addresses.isNotEmpty && !addresses.any(privateAddress);
}

/// Provider links must not point the app at the viewer's own network.
bool _localHost(String host) {
  if (host.toLowerCase() == 'localhost') return true;
  final address = InternetAddress.tryParse(host);
  return address != null && privateAddress(address);
}

/// Loopback, link-local, private, shared (CGNAT), unspecified or multicast,
/// including IPv4 addresses mapped into IPv6.
bool privateAddress(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return true;
  }
  final b = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) return _privateV4(b);
  final mapped =
      b.take(10).every((x) => x == 0) && b[10] == 0xff && b[11] == 0xff;
  if (mapped) return _privateV4(b.sublist(12));
  return b.every((x) => x == 0) || (b[0] & 0xfe) == 0xfc;
}

bool _privateV4(List<int> b) =>
    b[0] == 10 ||
    b[0] == 0 ||
    b[0] == 127 ||
    (b[0] == 169 && b[1] == 254) ||
    (b[0] == 100 && b[1] >= 64 && b[1] < 128) ||
    (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
    (b[0] == 192 && b[1] == 168) ||
    b[0] >= 224;
