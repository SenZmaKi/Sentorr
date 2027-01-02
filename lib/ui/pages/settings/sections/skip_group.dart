import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../../tmdb/client.dart';
import '../../../components/buttons.dart';
import '../../../components/toggle.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import '../settings_search.dart';

/// Skipping intros and credits: what happens, and where times come from.
class SkipGroup extends ConsumerWidget {
  const SkipGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider.select((s) => s.skip));
    final notifier = ref.read(settingsProvider.notifier);
    void edit(SkipSettings Function(SkipSettings) change) =>
        notifier.update((a) => a.copyWith(skip: change(a.skip)));
    return SettingsGroup(
      title: 'Intros and credits',
      keywords: 'skip',
      children: [
        _autoSkip(
          icon: Icons.fast_forward_rounded,
          title: 'Skip intros automatically',
          subtitle: 'After a short countdown, unless you choose to watch',
          keywords: 'auto skip intro opening theme song',
          value: s.autoSkipIntro,
          onChanged: (v) => edit((s) => s.copyWith(autoSkipIntro: v)),
        ),
        _autoSkip(
          icon: Icons.history_rounded,
          title: 'Skip recaps automatically',
          subtitle: 'Scenes from earlier episodes, where their times are known',
          keywords: 'auto skip recap previously on',
          value: s.autoSkipRecap,
          onChanged: (v) => edit((s) => s.copyWith(autoSkipRecap: v)),
        ),
        _autoSkip(
          icon: Icons.movie_outlined,
          title: 'Skip credits automatically',
          subtitle: 'When more of the episode follows, such as a last scene',
          keywords: 'auto skip credits outro ending post-credits scene',
          value: s.autoSkipCredits,
          onChanged: (v) => edit((s) => s.copyWith(autoSkipCredits: v)),
        ),
        SettingsTile(
          icon: Icons.timer_outlined,
          title: 'Skip countdown',
          subtitle: 'How long a skip button counts down',
          disabledBecause: s.autoSkips
              ? null
              : 'Nothing is skipped automatically',
          keywords: 'auto skip intro recap credits outro delay seconds',
          trailing: NumberField(
            value: s.autoSkipDelaySeconds,
            min: 1,
            max: 30,
            unit: 's',
            semanticLabel: 'Skip countdown',
            onSubmitted: (n) =>
                edit((s) => s.copyWith(autoSkipDelaySeconds: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.skip_next_rounded,
          title: 'Play next episode automatically',
          subtitle:
              'Starts the next episode shortly after the credits begin, or at '
              'the end when credits are unknown',
          keywords:
              'autoplay auto play next episode credits countdown binge '
              'continue',
          trailing: SToggle(
            value: s.autoPlayNext,
            semanticLabel: 'Play next episode automatically',
            onChanged: (v) => edit((s) => s.copyWith(autoPlayNext: v)),
          ),
        ),
        _SourceOrder(settings: s, edit: edit),
      ],
    );
  }

  SettingsTile _autoSkip({
    required IconData icon,
    required String title,
    required String subtitle,
    required String keywords,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => SettingsTile(
    icon: icon,
    title: title,
    subtitle: subtitle,
    keywords: keywords,
    trailing: SToggle(value: value, semanticLabel: title, onChanged: onChanged),
  );
}

IconData _icon(SkipSource source) => switch (source) {
  SkipSource.chapters => Icons.bookmarks_outlined,
  SkipSource.audio => Icons.graphic_eq_rounded,
  SkipSource.video => Icons.movie_outlined,
  SkipSource.introDb => Icons.public_rounded,
  SkipSource.theIntroDb => Icons.travel_explore_rounded,
};

String _title(SkipSource source) => switch (source) {
  SkipSource.chapters => 'File chapters',
  SkipSource.audio => 'Episode audio',
  SkipSource.video => 'Credits frames',
  SkipSource.introDb => 'IntroDB',
  SkipSource.theIntroDb => 'TheIntroDB',
};

String _subtitle(SkipSource source) => switch (source) {
  SkipSource.chapters =>
    'Chapters the release names, such as Opening, Intro, Ending or Credits. '
        'Common in anime and MKV releases',
  SkipSource.audio =>
    'Finds the intro and credits music an episode shares with others of '
        'its season. Starts from the second episode you play',
  SkipSource.video =>
    'Recognises credits from the picture near the end. Animated colour '
        'endings may be missed',
  SkipSource.introDb =>
    'Community timestamps, looked up by title. Contains data from IntroDB '
        '(introdb.app), available under the ODbL',
  SkipSource.theIntroDb =>
    'More community timestamps, from theintrodb.org. Titles are matched '
        'through TMDB. This product uses the TMDB API but is not endorsed '
        'or certified by TMDB',
};

/// TheIntroDB needs TMDB ids, so builds without a TMDB token leave it out.
bool _available(SkipSource source) =>
    source != SkipSource.theIntroDb || tmdbReadToken.isNotEmpty;

/// The sources, most trusted first: drag a row by its handle to reorder,
/// as with tracked anime in Senpwai. The buttons move a row with a keyboard
/// or a remote, and are offered as accessibility actions too.
class _SourceOrder extends StatefulWidget implements SettingsSearchable {
  const _SourceOrder({required this.settings, required this.edit});

  final SkipSettings settings;
  final void Function(SkipSettings Function(SkipSettings)) edit;

  static const _keywords = 'detection source priority order drag intro credits';

  @override
  SettingsTerms get terms {
    final sources = SkipSource.values.where(_available);
    return SettingsTerms(
      'Intro and credits sources',
      subtitle: sources.map(_subtitle).join(' '),
      keywords: '$_keywords ${sources.map(_title).join(' ')}',
    );
  }

  @override
  State<_SourceOrder> createState() => _SourceOrderState();
}

class _SourceOrderState extends State<_SourceOrder> {
  /// Shown order: updated on drop, before the settings finish saving, so
  /// the row does not jump back meanwhile.
  late var _order = _shown(widget.settings.order);

  static List<SkipSource> _shown(List<SkipSource> order) =>
      order.where(_available).toList();

  @override
  void didUpdateWidget(_SourceOrder old) {
    super.didUpdateWidget(old);
    if (old.settings.order != widget.settings.order) {
      _order = _shown(widget.settings.order);
    }
  }

  void _move(int from, int to) {
    final order = List.of(_order);
    order.insert(to, order.removeAt(from));
    setState(() => _order = order);
    // Hidden sources keep their place in the saved order.
    final saved = widget.settings.order;
    final shown = order.iterator;
    widget.edit(
      (s) => s.copyWith(
        order: [
          for (final source in saved)
            _available(source) ? (shown..moveNext()).current : source,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    // A remote moves rows with their buttons, and goes past a list within
    // the page as another pane.
    if (context.input == InputMode.remote) {
      return Column(
        children: [for (var i = 0; i < order.length; i++) _row(i, drag: false)],
      );
    }
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: order.length,
      // Flutter has already adjusted the destination for the removed row.
      onReorderItem: _move,
      itemBuilder: (context, i) => _row(i, drag: true),
    );
  }

  Widget _row(int i, {required bool drag}) {
    final c = context.colors;
    final order = _order;
    final source = order[i];
    return Semantics(
      key: ValueKey(source),
      container: true,
      customSemanticsActions: {
        if (i > 0)
          CustomSemanticsAction(label: 'Trust ${_title(source)} more'): () =>
              _move(i, i - 1),
        if (i < order.length - 1)
          CustomSemanticsAction(label: 'Trust ${_title(source)} less'): () =>
              _move(i, i + 1),
      },
      child: ColoredBox(
        // Opaque while dragged, so the lifted row hides those beneath.
        color: context.depth.of(SurfaceDepth.raised).fill,
        child: SettingsTile(
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (drag) ...[
                ReorderableDragStartListener(
                  index: i,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Tooltip(
                      message: 'Drag to reorder',
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        size: IconSizes.control,
                        color: c.foregroundMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.s8),
              ],
              Icon(
                _icon(source),
                size: IconSizes.control,
                color: c.foregroundMuted,
              ),
            ],
          ),
          title: '${i + 1}. ${_title(source)}',
          subtitle: _subtitle(source),
          keywords: _SourceOrder._keywords,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SIconButton(
                icon: Icons.keyboard_arrow_up_rounded,
                tooltip: 'Move ${_title(source)} up',
                onPressed: i == 0 ? null : () => _move(i, i - 1),
              ),
              SIconButton(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: 'Move ${_title(source)} down',
                onPressed: i == order.length - 1 ? null : () => _move(i, i + 1),
              ),
              const SizedBox(width: Space.s8),
              SToggle(
                value: widget.settings.enabled(source),
                semanticLabel: 'Use ${_title(source)}',
                onChanged: (v) => widget.edit((s) => s.toggled(source, v)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
