import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../search/notifier.dart';
import '../../../search/recent.dart';
import '../../components/buttons.dart';
import '../../components/chips.dart';
import '../../shared/theme/theme.dart';

/// Recent searches as chips that run them again, and a way to forget them.
class RecentSearchChips extends ConsumerWidget {
  const RecentSearchChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final terms = ref.watch(recentSearchesProvider);
    if (terms.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s16),
      child: Wrap(
        spacing: Space.s8,
        runSpacing: Space.s4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Recent',
            style: context.type.bodySmall.copyWith(
              color: context.colors.foregroundSecondary,
            ),
          ),
          for (final term in terms)
            SChip(
              label: term,
              semanticLabel: 'Search for $term',
              onTap: () => ref
                  .read(searchProvider.notifier)
                  .update((q) => q.copyWith(term: term)),
            ),
          SButton.ghost(
            label: 'Clear recent',
            onPressed: ref.read(recentSearchesProvider.notifier).clear,
          ),
        ],
      ),
    );
  }
}
