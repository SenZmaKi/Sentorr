import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../search/notifier.dart';
import '../../components/buttons.dart';
import '../../components/inputs.dart';
import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// The search field, with the Filters button beside it: only its icon when
/// [compact], where the text needs the room and chips below list filters.
class SearchField extends ConsumerWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    required this.onClear,
    required this.compact,
    required this.filtersOpen,
    required this.onFilters,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final bool compact;

  /// Whether they are expanded below; null when they open on their own.
  final bool? filtersOpen;
  final VoidCallback onFilters;

  /// Down goes on to the page, rather than to the end of the text.
  KeyEventResult _key(BuildContext context, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    // Then it picks an input method's candidate.
    final composing = controller.value.isComposingRangeValid;
    if (composing && context.input.canHover) return KeyEventResult.ignored;
    return focusNode.focusInDirection(TraversalDirection.down)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(searchProvider.select((s) => s.query.filterCount));
    final label = count == 0 ? 'Filters' : 'Filters · $count';
    return Row(
      children: [
        Expanded(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) => _key(context, event),
            child: InitialFocus(
              child: STextField(
                controller: controller,
                focusNode: focusNode,
                hint: 'Search movies, series and people',
                semanticLabel: 'Search movies, series and people',
                prefixIcon: Icons.search,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                onChanged: ref.read(searchProvider.notifier).setTerm,
                onSubmitted: onSubmitted,
                trailing: controller.text.isEmpty
                    ? null
                    : SIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Clear search',
                        onPressed: onClear,
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.s8),
        if (compact)
          SIconButton(
            icon: Icons.tune_rounded,
            tooltip: label,
            selected: count > 0,
            onPressed: onFilters,
          )
        else
          Semantics(
            expanded: filtersOpen,
            child: SButton(
              label: label,
              icon: filtersOpen ?? false
                  ? Icons.expand_less_rounded
                  : Icons.tune_rounded,
              onPressed: onFilters,
            ),
          ),
      ],
    );
  }
}
