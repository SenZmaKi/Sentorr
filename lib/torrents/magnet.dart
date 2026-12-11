/// A v1 info hash as lowercase hex, or null when [value] is not one.
String? infoHash(Object? value) {
  final text = '$value';
  if (!RegExp(r'^[a-fA-F0-9]{40}$').hasMatch(text) ||
      RegExp(r'^0+$').hasMatch(text)) {
    return null;
  }
  return text.toLowerCase();
}

Uri magnetFor(String hash, String name) => Uri(
  scheme: 'magnet',
  queryParameters: {'xt': 'urn:btih:$hash', 'dn': name},
);

/// The v1 info hash a magnet names, in hex or the older base32 form.
String? magnetHash(Uri? uri) {
  if (uri?.scheme != 'magnet') return null;
  try {
    for (final xt in uri!.queryParametersAll['xt'] ?? <String>[]) {
      if (xt.toLowerCase().startsWith('urn:btih:')) {
        final value = xt.substring(9);
        return infoHash(value.length == 32 ? _base32Hex(value) : value);
      }
    }
  } on FormatException {
    // Provider-controlled percent escapes can contain invalid UTF-8.
    return null;
  }
  return null;
}

const _base32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// 32 base32 characters are exactly the 20 bytes of a v1 hash.
String? _base32Hex(String value) {
  final bytes = <int>[];
  var buffer = 0, bits = 0;
  for (final char in value.toUpperCase().split('')) {
    final digit = _base32.indexOf(char);
    if (digit < 0) return null;
    buffer = (buffer << 5) | digit;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      bytes.add((buffer >> bits) & 0xff);
    }
  }
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
