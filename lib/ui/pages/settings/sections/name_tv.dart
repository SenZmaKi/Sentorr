import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/errors/error_reports.dart';
import '../../../../sync/commands/sender.dart';
import '../../../../sync/models.dart';
import '../../../../sync/naming.dart';
import '../../../components/buttons.dart';
import '../../../components/remote/remote.dart';
import '../../../shared/theme/theme.dart';

/// Asks which room [tv], just paired and without a name of its own, is in,
/// and names it after the answer.
class NameTv extends ConsumerWidget {
  const NameTv(this.tv, {super.key, required this.onDone});

  final PairedDevice tv;
  final VoidCallback onDone;

  static const _rooms = ['Living room', 'Bedroom', 'Kitchen'];

  Future<void> _name(WidgetRef ref, String room) async {
    final sender = ref.read(commandSenderProvider);
    onDone();
    final result = await sender.send(
      tv.id,
      renameCommand,
      arguments: {'name': roomTv(room, tv.name)},
      // The two may not have connected yet.
      expires: const Duration(seconds: 20),
      waits: true,
    );
    if (result.status == CommandStatus.done) return;
    ErrorReports.report(
      "Couldn't name the TV",
      StateError(
        result.reason ?? 'It did not answer. Name it in its settings.',
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Space.s8,
    children: [
      Text(
        'Which room is it in?',
        style: context.type.body.copyWith(
          color: context.colors.foregroundSecondary,
        ),
      ),
      for (final (i, room) in _rooms.indexed)
        if (i == 0)
          InitialFocus(child: _button(ref, room))
        else
          _button(ref, room),
    ],
  );

  Widget _button(WidgetRef ref, String room) => SButton(
    label: '$room TV',
    icon: Icons.tv_rounded,
    onPressed: () => unawaited(_name(ref, room)),
  );
}
