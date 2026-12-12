import 'dart:convert';

import 'package:cryptography/cryptography.dart';

const sourceDirectoryPublicKeyBase64 =
    'ETWKqK5NFZvKBkvIiWORWChD69qTYIXIC+dTCzfdIM8=';

const updateManifestPublicKeyBase64 =
    'wzJKP7JCXmskwQ797Z+HW6fERpvr+031TlJOoirfdzs=';

Future<Map<String, dynamic>> decodeSignedJsonEnvelope(
  String envelopeText, {
  required String publicKeyBase64,
}) async {
  final envelope = jsonDecode(envelopeText);
  if (envelope is! Map<String, dynamic> ||
      envelope['payload'] is! String ||
      envelope['signature'] is! String) {
    throw const FormatException('Invalid signed JSON envelope.');
  }

  final payload = base64Url.decode(
    base64Url.normalize(envelope['payload'] as String),
  );
  final signatureBytes = base64.decode(envelope['signature'] as String);
  // Ed25519 throws a StateError for other lengths; callers expect a
  // FormatException for any untrusted envelope.
  if (signatureBytes.length != 64) {
    throw const FormatException('Invalid signed JSON signature.');
  }
  final publicKeyBytes = base64.decode(publicKeyBase64);
  final verified = await Ed25519().verify(
    payload,
    signature: Signature(
      signatureBytes,
      publicKey: SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519),
    ),
  );
  if (!verified) {
    throw const FormatException('Invalid signed JSON signature.');
  }

  final decoded = jsonDecode(utf8.decode(payload));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Signed JSON payload must be an object.');
  }
  return decoded;
}
