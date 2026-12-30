import 'dart:io';

import 'package:dio/dio.dart';

/// Why an update failed, in words for the viewer; the log has the details.
String updateProblem(Object error) => switch (error) {
  DioException(:final response?) =>
    'The update server refused the request (${response.statusCode}). Try again '
        'later.',
  DioException() || SocketException() || HttpException() =>
    'Could not reach the update server. Check your connection.',
  FileSystemException() =>
    'The update could not be saved. Check your free disk space.',
  FormatException() =>
    'The update could not be verified, so it was not used. Try again later.',
  // Written for the viewer, e.g. to open Sentorr first.
  StateError(:final message) => message,
  UnsupportedError(:final message?) => message,
  _ => 'The update did not work. Try again.',
};
