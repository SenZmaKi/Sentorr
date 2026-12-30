import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../components/text_link.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';

/// Key people by role, in the source's order and wording: directors or
/// creators, writers, stars.
List<(String, List<ImdbCredit>)> keyPeople(ImdbTitleDetails? details) {
  final byRole = <String, List<ImdbCredit>>{};
  for (final c in details?.principalCredits ?? const <ImdbCredit>[]) {
    byRole.putIfAbsent(c.category, () => []).add(c);
  }
  return [for (final MapEntry(:key, :value) in byRole.entries) (key, value)];
}

/// "Directors  Denis Villeneuve": the role muted, each name leading to the
/// person's page.
class KeyPeople extends ConsumerWidget {
  const KeyPeople({
    super.key,
    required this.role,
    required this.credits,
    this.onOpen,
  });

  final String role;
  final List<ImdbCredit> credits;

  /// Runs before a person opens, e.g. to close a dialog.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final type = context.type.bodySmall;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.s12,
      children: [
        Text(
          role,
          style: type.copyWith(
            color: c.foregroundMuted,
            fontWeight: FontWeight.w500,
          ),
        ),
        for (final credit in credits)
          TextLink(
            credit.person.name,
            style: type.copyWith(color: c.foreground),
            onTap: () {
              final routes = ref.read(openRoutesProvider.notifier);
              onOpen?.call();
              routes.openPerson(credit.person, categoryId: credit.categoryId);
            },
          ),
      ],
    );
  }
}
