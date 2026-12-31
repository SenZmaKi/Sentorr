import 'package:flutter/material.dart';

import '../shared/theme/theme.dart';
import 'surface.dart';

/// Label and value pairs on one grouped surface, divided by hairlines.
class FactTable extends StatelessWidget {
  const FactTable(this.rows, {super.key});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DepthBox(
      style: context.depth.of(SurfaceDepth.raised),
      radius: Radii.card,
      child: Column(
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: c.borderSubtle),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.s16,
                vertical: Space.s12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(
                      label,
                      style: context.type.caption.copyWith(
                        color: c.foregroundMuted,
                        height: 20 / 12,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: context.type.bodySmall.copyWith(
                        color: c.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
