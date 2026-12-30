import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What keeps downloads from going on while the app is in the background,
/// in words for the viewer; null while nothing does. Only Android, which
/// needs a service for that, ever refuses.
final backgroundProtectionProvider =
    NotifierProvider<BackgroundProtection, String?>(BackgroundProtection.new);

class BackgroundProtection extends Notifier<String?> {
  static const refused =
      'Android won\'t let downloads run in the background right now. Keep '
      'Sentorr open for them to go on.';

  @override
  String? build() => null;

  void report({required bool blocked}) => state = blocked ? refused : null;
}
