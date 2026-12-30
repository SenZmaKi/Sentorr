import 'package:flutter/material.dart';

import '../../shared/errors/error_reports.dart';
import 'buttons.dart';
import 'confirm_dialog.dart';

/// Marks a season or collection watched, or clears that once confirmed.
class GroupWatchedButton extends StatefulWidget {
  const GroupWatchedButton({
    super.key,
    required this.name,
    required this.seen,
    required this.clearing,
    required this.onMark,
  });

  /// What it marks, mid-sentence, e.g. `season 3`.
  final String name;
  final bool seen;

  /// What marking it unwatched does, for the confirmation.
  final String clearing;
  final Future<void> Function(bool watched) onMark;

  @override
  State<GroupWatchedButton> createState() => _GroupWatchedButtonState();
}

class _GroupWatchedButtonState extends State<GroupWatchedButton> {
  bool _busy = false;

  Future<void> _toggle() async {
    final watched = !widget.seen;
    final state = watched ? 'watched' : 'unwatched';
    if (!watched &&
        !await confirm(
          context,
          title: 'Mark ${widget.name} unwatched?',
          message: widget.clearing,
          confirmLabel: 'Mark unwatched',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onMark(watched);
    } catch (error, stack) {
      ErrorReports.report("Couldn't mark ${widget.name} $state", error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SIconButton(
    icon: widget.seen ? Icons.remove_done_rounded : Icons.done_all_rounded,
    tooltip: 'Mark ${widget.name} ${widget.seen ? 'unwatched' : 'watched'}',
    selected: widget.seen,
    onPressed: _busy ? null : _toggle,
  );
}
