import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../search/notifier.dart';
import '../../../search/recent.dart';
import '../../components/buttons.dart';
import '../../components/chips.dart';
import '../../shared/theme/theme.dart';
import 'chip_line.dart';

/// Recent searches as chips that run them again, and a way to forget them.
class RecentSearchChips extends ConsumerWidget {
  const RecentSearchChips({super.key, required this.onSearch});

  /// After one was run again, and these are about to go.
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final terms = ref.watch(recentSearchesProvider);
    if (terms.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s16),
      child: ChipLine(
        leading: Text(
          'Recent',
          style: context.type.bodySmall.copyWith(
            color: context.colors.foregroundSecondary,
          ),
        ),
        chips: {
          for (final term in terms)
            term: SChip(
              label: term,
              semanticLabel: 'Search for $term',
              onTap: () {
                ref
                    .read(searchProvider.notifier)
                    .update((q) => q.copyWith(term: term));
                onSearch();
              },
            ),
        },
        action: SButton.ghost(
          label: 'Clear recent',
          onPressed: ref.read(recentSearchesProvider.notifier).clear,
        ),
      ),
    );
  }
}
