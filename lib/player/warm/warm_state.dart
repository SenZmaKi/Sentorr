import 'package:flutter/foundation.dart';

import 'warm_request.dart';

enum WarmStage { preparing, ready, failed }

/// How far a preparation is, for whoever offers to move playback here.
@immutable
class WarmState {
  const WarmState(this.request, this.stage, {this.position, this.problem});
  final WarmRequest request;
  final WarmStage stage;

  /// Where the held frame is; set when [WarmStage.ready]. Playing on from
  /// exactly here is the fastest start, as nothing has to be decoded first.
  final Duration? position;

  /// Why it failed, in the viewer's terms.
  final String? problem;
}
