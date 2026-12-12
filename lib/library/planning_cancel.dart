import 'package:dio/dio.dart';

/// Lets a cancelled season stop waiting on metadata or search immediately.
/// Work already started when cancelled is left to fail unobserved.
Future<T> whilePlanning<T>(Future<T> work, CancelToken? cancel) {
  if (cancel?.isCancelled ?? false) {
    work.ignore();
    throw cancel!.cancelError!;
  }
  return cancel == null
      ? work
      : Future.any([work, cancel.whenCancel.then<T>((error) => throw error)]);
}

extension PlanningCancellation on CancelToken {
  void throwIfCancellationRequested() {
    if (isCancelled) throw cancelError!;
  }
}
