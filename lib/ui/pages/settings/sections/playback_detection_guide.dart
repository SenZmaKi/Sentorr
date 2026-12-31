import 'package:flutter/material.dart';

import '../../../shared/theme/theme.dart';

/// Example pictures of the test video, working and broken, to compare with.
class PlaybackDetectionGuide extends StatelessWidget {
  const PlaybackDetectionGuide({super.key});

  static const _examples = [
    ('good', 'Looks right', true),
    ('colors', 'Wrong colors', false),
    ('stripes', 'Stripes or blocks', false),
    ('green', 'Green or black areas', false),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth < 440 ? 2 : 4;
      final width = (constraints.maxWidth - Space.s8 * (columns - 1)) / columns;
      return Wrap(
        spacing: Space.s8,
        runSpacing: Space.s8,
        children: [
          for (final (name, label, good) in _examples)
            SizedBox(
              width: width.floorToDouble(),
              child: _example(context, name, label, good),
            ),
        ],
      );
    },
  );

  Widget _example(BuildContext context, String name, String label, bool good) {
    final colors = context.colors;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.control),
            child: AspectRatio(
              aspectRatio: 1920 / 804,
              child: Image.asset(
                'assets/playback_compatibility/example_$name.png',
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
          ),
          const SizedBox(height: Space.s4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                good ? Icons.check_circle_rounded : Icons.cancel_rounded,
                size: 14,
                color: good ? colors.success : colors.error,
                semanticLabel: good ? 'Good' : 'Broken',
              ),
              const SizedBox(width: Space.s4),
              Expanded(
                child: Text(
                  label,
                  style: context.type.caption.copyWith(
                    color: colors.foregroundSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
