import 'package:flutter/material.dart';

import '../../components/link_destination.dart';
import '../../shared/theme/theme.dart';

/// Stands in for what a link named but the page does not have.
class NotListed extends StatelessWidget {
  const NotListed(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LinkDestination(
      child: Padding(
        padding: const EdgeInsets.all(Space.s12),
        child: Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: IconSizes.control,
              color: c.foregroundMuted,
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Text(
                message,
                style: context.type.bodySmall.copyWith(
                  color: c.foregroundSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
