import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../search/notifier.dart';
import '../../../search/recent.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/person_card.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';

/// People a search is most likely after, opening their pages.
class PeopleRow extends ConsumerWidget {
  const PeopleRow({super.key});

  static const _avatar = 72.0;
  static const _width = 128.0;

  // Room around tiles for raised shadows and the focus ring.
  static const _bleed = Space.s8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(searchProvider.select((s) => s.results.people));
    if (people.isEmpty) return const SizedBox.shrink();
    final lines = CardLines(MediaQuery.textScalerOf(context));
    return Padding(
      padding: const EdgeInsets.only(top: Space.s16),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'People',
        child: SizedBox(
          height: _avatar + PersonCard.textHeight(lines) + _bleed * 2,
          child: FocusGroup.row(
            itemCount: people.length,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(vertical: _bleed),
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.s8),
              itemBuilder: (context, i) {
                final person = people[i].person;
                return FocusItem(
                  key: ValueKey(person.id),
                  index: i,
                  id: person.id,
                  child: SizedBox(
                    width: _width,
                    child: PersonCard(
                      name: person.name,
                      avatar: _avatar,
                      image: person.image,
                      role: people[i].knownFor,
                      onTap: () {
                        ref
                            .read(recentSearchesProvider.notifier)
                            .add(ref.read(searchProvider).query.term);
                        ref.openPerson(person);
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
