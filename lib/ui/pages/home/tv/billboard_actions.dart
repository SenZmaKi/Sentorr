import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../home/catalog_rows.dart';
import '../../../../shared/net/online.dart';
import '../../../components/buttons.dart';
import '../../../components/interactive.dart';
import '../../../components/motion.dart';
import '../../../components/pick_up_button.dart';
import '../../../components/remote/remote.dart';
import '../../../components/skeleton.dart';
import '../../../shared/download_actions.dart';
import '../../../shared/play_route.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../../../shared/title_route.dart';
import 'featured.dart';

/// What to do with the featured title, first on the page and scrolled away
/// with it once the viewer goes down to the rows.
class BillboardActions extends ConsumerWidget {
  const BillboardActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Space.s24,
      Space.s16,
      Space.s24,
      Space.s32,
    ),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (focused) {
        final kept = ref.read(keptFeaturedProvider.notifier);
        focused ? kept.hold(ref.read(featuredNowProvider)) : kept.release();
      },
      // Returned to where it was left, and spaced for the focus ring.
      child: FocusGroup(
        child: Wrap(
          spacing: Space.s16,
          runSpacing: Space.s16,
          children: _children(context, ref),
        ),
      ),
    ),
  );

  List<Widget> _children(BuildContext context, WidgetRef ref) {
    final now = ref.watch(featuredNowProvider);
    if (now == null) {
      final online = ref.watch(onlineProvider);
      final all = ref.watch(featuredProvider);
      return [
        InitialFocus(
          child: !online
              ? _Retry(
                  key: const ValueKey('check'),
                  label: 'Check connection',
                  onPressed: () => ref.read(onlineProvider.notifier).check(),
                )
              : all.hasError || all.hasValue
              ? _Retry(
                  key: const ValueKey('retry'),
                  label: 'Try again',
                  onPressed: () {
                    ref.invalidate(catalogRowProvider(CatalogRow.trending));
                    return ref.read(featuredTitlesProvider.future);
                  },
                )
              : const _LoadingPlay(),
        ),
      ];
    }
    final show = now.info.show;
    final all = ref.watch(featuredProvider).value ?? const [];
    return [
      InitialFocus(
        child: switch (now.pick) {
          final pick? => SButton.primary(
            label: switch (pick.next.item) {
              final item when item.isEpisode =>
                '${pick.replay ? 'Replay' : 'Play'} '
                    '${episodeCode(item.season, item.episode)}',
              _ => 'Play',
            },
            icon: Icons.play_arrow_rounded,
            onPressed: () => ref.playDownload(pick.next),
          ),
          null => PickUpButton(
            titleId: show.id,
            onPressed: () => ref.playOrPickUp(show),
          ),
        },
      ),
      SButton(
        label: 'Details',
        icon: Icons.info_outline_rounded,
        onPressed: () => ref.openTitle(show),
      ),
      if (all.length > 1) ...[
        SButton(
          label: 'Next title',
          icon: Icons.skip_next_rounded,
          onPressed: () =>
              ref.read(keptFeaturedProvider.notifier).nextAfter(now),
        ),
        _Dots(
          count: all.length,
          index: all.indexWhere((f) => f.info.id == now.info.id),
        ),
      ],
    ];
  }
}

/// Focusable, so the remote has somewhere to be, right where Play will come.
class _LoadingPlay extends StatelessWidget {
  const _LoadingPlay();

  @override
  Widget build(BuildContext context) => Interactive(
    onTap: () {},
    semanticLabel: 'Loading featured titles',
    builder: (context, _) => Skeleton(
      width: 160,
      height: context.density.control,
      radius: Radii.control,
      tone: SkeletonTone.content,
    ),
  );
}

/// Says it is busy until the attempt is over, whether or not it helped.
class _Retry extends StatefulWidget {
  const _Retry({super.key, required this.label, required this.onPressed});

  final String label;
  final Future<void> Function() onPressed;

  @override
  State<_Retry> createState() => _RetryState();
}

class _RetryState extends State<_Retry> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } catch (_) {
      // The billboard goes on saying what is wrong.
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => SButton.primary(
    label: widget.label,
    icon: Icons.refresh_rounded,
    loading: _busy,
    onPressed: _run,
  );
}

/// Which of the featured titles is shown.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});

  final int count, index;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Featured title ${index + 1} of $count',
    child: SizedBox(
      height: context.density.control,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.s8,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: reduceMotion(context) ? Duration.zero : Motion.panel,
              width: i == index ? Space.s24 : Space.s8,
              height: Space.s8,
              decoration: BoxDecoration(
                color: i == index
                    ? context.colors.foreground
                    : context.colors.foregroundMuted.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(Radii.full),
              ),
            ),
        ],
      ),
    ),
  );
}
