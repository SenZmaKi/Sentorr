import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import 'models.dart';

/// Shared by every screen that needs one title's details, so a hero,
/// a backdrop and series metadata reuse one request.
final titleDetailsProvider = FutureProvider.autoDispose
    .family<ImdbTitleDetails, String>((ref, id) async {
      final cancel = CancelToken();
      // Queue builders also read .future without a widget listener. Keep that
      // request alive, then release unused details when their listeners leave;
      // the HTTP disk cache can satisfy a later visit.
      final keep = ref.keepAlive();
      ref.onDispose(() {
        cancel.cancel();
      });
      try {
        final details = await ref
            .watch(imdbRepositoryProvider)
            .getTitleDetails(id, previewLimit: 20, cancelToken: cancel);
        if (ref.mounted) keep.close();
        return details;
      } catch (_) {
        keep.close();
        rethrow;
      }
    });

/// One person's profile and the start of their filmography, for their page.
final personDetailsProvider = AsyncNotifierProvider.autoDispose
    .family<PersonDetailsNotifier, ImdbPersonDetails, String>(
      PersonDetailsNotifier.new,
    );

class PersonDetailsNotifier extends AsyncNotifier<ImdbPersonDetails> {
  PersonDetailsNotifier(this.id);

  final String id;

  @override
  Future<ImdbPersonDetails> build() => _fetch();

  Future<ImdbPersonDetails> _fetch({bool refresh = false}) {
    final cancel = CancelToken();
    ref.onDispose(cancel.cancel);
    return ref
        .read(imdbRepositoryProvider)
        .getPerson(id, refresh: refresh, cancelToken: cancel);
  }

  /// Asks IMDb again rather than the cache, whose answer may be what
  /// failed. A profile already shown stays when this fails.
  Future<void> retry() async {
    final shown = state.hasValue;
    if (!shown) state = const AsyncLoading();
    final next = await AsyncValue.guard(() => _fetch(refresh: true));
    if (ref.mounted && !(shown && next.hasError)) state = next;
  }
}
