import 'package:flutter/material.dart';

import '../../../torrents/filters.dart';
import '../../components/buttons.dart';
import '../../components/inputs.dart';
import '../../components/menu.dart';
import '../../shared/theme/theme.dart';

/// The picker's search, order and filters in one line, for where its rows need
/// the height more. What is in effect is in the buttons' names.
class CondensedPickerBar extends StatelessWidget {
  const CondensedPickerBar({
    super.key,
    required this.title,
    required this.onSearch,
    required this.filters,
    required this.filtersOpen,
    required this.onToggleFilters,
    required this.onChanged,
    this.trailing,
  });

  final TextEditingController? title;
  final ValueChanged<String>? onSearch;
  final TorrentFilters filters;
  final bool filtersOpen;
  final VoidCallback onToggleFilters;
  final ValueChanged<TorrentFilters> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final active = filters.activeCount;
    return Row(
      children: [
        Expanded(
          child: onSearch == null
              ? const SizedBox.shrink()
              : STextField(
                  controller: title,
                  prefixIcon: Icons.search,
                  hint: 'Search under another title',
                  semanticLabel: 'Title to search for',
                  textInputAction: TextInputAction.search,
                  onSubmitted: onSearch,
                ),
        ),
        const SizedBox(width: Space.s4),
        ActionMenu(
          title: 'Sort torrents',
          actions: [
            for (final sort in TorrentSort.values)
              MenuAction(
                sort.label,
                checked: sort == filters.sort,
                stayOpen: false,
                onPressed: () => onChanged(filters.copyWith(sort: sort)),
              ),
          ],
          builder: (context, menu) => SIconButton(
            icon: Icons.sort_rounded,
            tooltip: 'Sort torrents: ${filters.sort.label}',
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
        SIconButton(
          icon: filtersOpen ? Icons.expand_less_rounded : Icons.tune_rounded,
          tooltip: active == 0 ? 'Filters' : 'Filters · $active',
          selected: filtersOpen || active > 0,
          onPressed: onToggleFilters,
        ),
        ?trailing,
      ],
    );
  }
}
