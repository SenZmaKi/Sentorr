import 'package:flutter/material.dart';

import '../../components/buttons.dart';
import '../../components/section_header.dart';
import '../../shared/theme/theme.dart';

/// Stands for a filmography with nothing Sentorr lists in it, saying what
/// it lists and where the rest is.
class NoFilmography extends StatelessWidget {
  const NoFilmography({super.key, required this.name, required this.onImdb});

  final String name;
  final VoidCallback onImdb;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SectionHeader(icon: Icons.view_list_rounded, title: 'Filmography'),
      const SizedBox(height: Space.s16),
      Text(
        'Sentorr lists acting, directing, writing and producing on movies '
        'and series, and has none for $name. IMDb may list other work.',
        style: context.type.bodySmall.copyWith(
          color: context.colors.foregroundSecondary,
        ),
      ),
      const SizedBox(height: Space.s12),
      SButton(
        label: 'Open on IMDb',
        icon: Icons.open_in_new_rounded,
        onPressed: onImdb,
      ),
    ],
  );
}
