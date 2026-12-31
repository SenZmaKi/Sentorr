import 'package:flutter/material.dart';

import '../../components/section_header.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';

/// Holds the filmography's place while the profile loads.
class FilmographyLoading extends StatelessWidget {
  const FilmographyLoading({super.key, required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeader(icon: Icons.view_list_rounded, title: 'Filmography'),
      const SizedBox(height: Space.s24),
      const Skeleton(height: 108, radius: Radii.control),
      const SizedBox(height: Space.s24),
      for (var i = 0; i < 6; i++)
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.s8,
            vertical: Space.s8,
          ),
          child: Row(
            children: [
              SizedBox(width: compact ? 40 : 56),
              const Skeleton(width: 40, height: 60, radius: Radii.chip),
              const SizedBox(width: Space.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Space.s4,
                  children: [
                    Skeleton.text(widthFactor: 0.5, style: context.type.label),
                    Skeleton.text(
                      widthFactor: 0.3,
                      style: context.type.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
