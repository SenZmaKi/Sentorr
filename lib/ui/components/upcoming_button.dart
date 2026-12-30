import 'package:flutter/material.dart';

import '../../imdb/models.dart';
import '../shared/title_format.dart';
import 'buttons.dart';

/// Stands where Play would for a title that is not out yet, saying when it
/// is.
class UpcomingButton extends StatelessWidget {
  const UpcomingButton(this.title, {super.key, this.released});

  final ImdbTitle title;
  final ImdbDate? released;

  @override
  Widget build(BuildContext context) => SButton(
    label: switch (partialDateLabel(released) ?? title.releaseYear) {
      final date? => 'Coming $date',
      null => 'Coming soon',
    },
    icon: Icons.event_outlined,
    onPressed: null,
  );
}
