import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../home/downloaded.dart';
import '../../../../imdb/providers.dart';
import '../../../../shared/net/online.dart';
import '../../../components/cards/card_parts.dart';
import '../../../components/motion.dart';
import '../../../components/skeleton.dart';
import '../../../shared/theme/theme.dart';
import 'billboard_artwork.dart';
import 'billboard_info.dart';
import 'featured.dart';

/// Artwork of the title the page is about, running to its edges and fading
/// into it beneath the words and the rows.
class BillboardBackdrop extends ConsumerWidget {
  const BillboardBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browsed = ref.watch(browsedProvider);
    final info = browsed ?? ref.watch(featuredNowProvider)?.info;
    final surface = context.colors.surface;
    Widget fade(Alignment begin, Alignment end, List<double> alphas) =>
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: begin,
              end: end,
              colors: [for (final a in alphas) surface.withValues(alpha: a)],
              stops: const [0, 0.5, 0.95],
            ),
          ),
        );
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          BillboardArtwork(
            info: info,
            // A tile has been settled on already.
            delay: browsed == null ? Browsed.settle : Duration.zero,
          ),
          fade(Alignment.centerLeft, Alignment.centerRight, [0.94, 0.72, 0]),
          fade(Alignment.topCenter, Alignment.bottomCenter, [0, 0.4, 1]),
        ],
      ),
    );
  }
}

/// Name, facts and synopsis of the focused title, or of the featured one.
/// Always [height] tall, so the rows beneath never move for it.
class BillboardCopy extends ConsumerWidget {
  const BillboardCopy({super.key});

  static double height(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    double line(TextStyle style) =>
        (scale.scale(style.fontSize!) * style.height!).ceilToDouble();
    final type = context.type;
    return Space.s24 +
        line(type.headline) +
        Space.s4 +
        line(type.bodySmall) +
        Space.s8 +
        line(type.body) * 2 +
        Space.s8;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info =
        ref.watch(browsedProvider) ?? ref.watch(featuredNowProvider)?.info;
    final Widget copy;
    if (info != null) {
      copy = _Info(info, key: ValueKey(info.id));
    } else if (!ref.watch(onlineProvider)) {
      copy = _Lines(
        key: const ValueKey('offline'),
        title: 'You’re offline',
        body: ref.watch(nearbyDownloadsProvider).isEmpty
            ? 'Nothing is downloaded yet. Download a movie or episode while '
                  'you’re online and it plays here without a connection.'
            : 'Showing what plays from your devices nearby. Everything else '
                  'returns when you reconnect.',
      );
    } else if (ref.watch(featuredProvider) case final all
        when all.hasError || all.hasValue) {
      copy = _Lines(
        key: const ValueKey('failed'),
        title: all.hasError
            ? 'Couldn’t load featured titles'
            : 'Nothing featured right now',
        body: all.hasError ? 'Check your connection.' : '',
      );
    } else {
      copy = const _Loading(key: ValueKey('loading'));
    }
    return SizedBox(
      height: height(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.s24, Space.s24, Space.s24, 0),
        child: AnimatedSwitcher(
          duration: reduceMotion(context) ? Duration.zero : Motion.panel,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [if (previous.isNotEmpty) previous.last, ?current],
          ),
          child: copy,
        ),
      ),
    );
  }
}

class _Info extends ConsumerWidget {
  const _Info(this.info, {super.key});

  final BillboardInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The artwork asks for the same details.
    final details = ref.watch(titleDetailsProvider(info.show.id)).value;
    return _Lines(
      title: info.show.title,
      facts: info.facts,
      body: info.synopsis ?? info.show.plot ?? details?.title.plot ?? '',
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines({
    super.key,
    required this.title,
    this.facts = const [],
    required this.body,
  });

  final String title;
  final List<MetaItem> facts;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, type = context.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type.headline.copyWith(color: c.foreground),
        ),
        const SizedBox(height: Space.s4),
        if (facts.isNotEmpty) ...[
          MetaLine(facts, color: c.foreground, style: type.bodySmall),
          const SizedBox(height: Space.s8),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Text(
            body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: type.body.copyWith(color: c.foregroundSecondary),
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    return Semantics(
      label: 'Loading',
      excludeSemantics: true,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Skeleton.text(widthFactor: .6, style: type.headline),
              const SizedBox(height: Space.s4),
              Skeleton.text(widthFactor: .4, style: type.bodySmall),
              const SizedBox(height: Space.s8),
              Skeleton.text(widthFactor: .95, style: type.body),
              Skeleton.text(widthFactor: .7, style: type.body),
            ],
          ),
        ),
      ),
    );
  }
}
