import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import '../imdb/providers.dart';
import 'paged.dart';

/// A title's cast in billing order, from the page its details bring on.
final castProvider = NotifierProvider.autoDispose
    .family<CastNotifier, Paged<ImdbCredit>, String>(CastNotifier.new);

class CastNotifier extends Notifier<Paged<ImdbCredit>> with Paging<ImdbCredit> {
  CastNotifier(this.titleId);

  final String titleId;

  @override
  Paged<ImdbCredit> build() {
    final first = ref.watch(
      titleDetailsProvider(titleId).select((d) => d.value?.credits),
    );
    return first == null ? const Paged([]) : Paged.of(first);
  }

  @override
  Paged<ImdbCredit> get paged => state;

  @override
  set paged(Paged<ImdbCredit> value) => state = value;

  @override
  Future<ImdbPage<ImdbCredit>> fetch(String? cursor, CancelToken cancel) => ref
      .read(imdbRepositoryProvider)
      .getCredits(titleId, limit: 50, cursor: cursor, cancelToken: cancel);
}
