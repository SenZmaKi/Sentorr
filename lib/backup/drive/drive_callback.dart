import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';

import '../watch_backup.dart';
import 'sign_in_page.dart';

final _log = Logger('sentorr.backup.auth');

/// The code Google redirects the browser to on [server], for our [state].
/// Answers the browser with the sign-in page; [bringBack] brings the app in
/// front once Google answers.
Future<String> waitForDriveCode(
  HttpServer server,
  String state, {
  String? returnLink,
  Future<void> Function()? bringBack,
}) {
  final done = Completer<String>();
  server.listen((request) async {
    try {
      await _answer(request, state, done, returnLink, bringBack);
    } catch (error) {
      // A browser that hangs up mid-reply must not crash the sign-in.
      _log.info('Drive callback reply failed: ${error.runtimeType}');
    }
  });
  return done.future;
}

Future<void> _answer(
  HttpRequest request,
  String state,
  Completer<String> done,
  String? returnLink,
  Future<void> Function()? bringBack,
) async {
  final query = request.uri.queryParameters;
  final mine = query['state'] == state;
  final code = query['code'];
  final failed = query['error'];
  _log.info(
    'Drive callback request: stateMatches=$mine, '
    'hasCode=${code != null}, hasError=${failed != null}',
  );
  // Browsers also ask for a favicon, and strangers may knock.
  if (!mine || (code == null && failed == null)) {
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
    return;
  }
  try {
    request.response.headers.contentType = ContentType.html;
    request.response.write(
      signInPage(signedIn: code != null, returnLink: returnLink),
    );
    await request.response.close();
    _log.info(
      'Drive callback response delivered; hasReturnLink=${returnLink != null}',
    );
  } catch (error) {
    // The page is courtesy; Google's answer already arrived with the request.
    _log.info('Drive callback page not delivered: ${error.runtimeType}');
  }
  if (done.isCompleted) return;
  unawaited(
    bringBack?.call().catchError((Object error) {
      _log.fine('Could not bring the window back: $error');
    }),
  );
  if (code == null) {
    done.completeError(const BackupException('Sign-in was cancelled.'));
  } else {
    done.complete(code);
  }
}
