import 'package:dio/dio.dart';

import '../cache.dart';
import '../connectivity.dart';

/// Reports requests that got no answer, before the cache can answer them
/// from disk, so the app can check whether it went offline.
class NetworkFailureInterceptor extends Interceptor {
  NetworkFailureInterceptor([this.onFailure]);

  final void Function()? onFailure;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (isNetworkFailure(err)) {
      // A cached answer resolved from here on reports itself as a fallback.
      err.requestOptions.extra[networkFailedKey] = true;
      onFailure?.call();
    }
    handler.next(err);
  }
}
