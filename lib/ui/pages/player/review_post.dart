import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/review_card.dart';
import '../../components/skeleton.dart';
import '../../components/text_link.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../title/review_dialog.dart';
import 'player_layout.dart';

/// One review in a list of them, as a comment under a video: who wrote it,
/// what they said and how it was taken. A long one is cut short until the
/// viewer asks for the rest, which opens in place of a dialog that would
/// cover the picture.
class ReviewPost extends StatefulWidget {
  const ReviewPost(this.review, {super.key});

  final ImdbReview review;

  @override
  State<ReviewPost> createState() => _ReviewPostState();
}

EdgeInsets _padding(BuildContext context) => EdgeInsets.symmetric(
  vertical: context.playerLayout.handheld ? Space.s12 : Space.s16,
);

/// Holds a post's place while the reviews load.
class ReviewPostSkeleton extends StatelessWidget {
  const ReviewPostSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: _padding(context),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Space.s12,
      children: [
        if (!context.playerLayout.handheld)
          const Skeleton(
            width: ControlHeights.standard,
            height: ControlHeights.standard,
            radius: Radii.full,
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Space.s4,
            children: [
              Skeleton.text(widthFactor: .3, style: context.type.caption),
              Skeleton.text(widthFactor: .5, style: context.type.label),
              for (final width in [.95, 1.0, .9, .65])
                Skeleton.text(
                  widthFactor: width,
                  style: context.type.bodySmall,
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ReviewPostState extends State<ReviewPost>
    with AutomaticKeepAliveClientMixin {
  static const _lines = ReviewCard.excerptLines;
  bool _whole = false;

  // Stays open while scrolled away.
  @override
  bool get wantKeepAlive => _whole;

  void _toggle() {
    setState(() => _whole = !_whole);
    updateKeepAlive();
  }

  bool _cut(BuildContext context, String text, TextStyle style, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: _lines,
    )..layout(maxWidth: width);
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    return cut;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: _padding(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.s12,
        children: [
          // The byline names them already; a phone's width is for the words.
          if (!context.playerLayout.handheld) _Initial(widget.review.author),
          Expanded(child: _words(context)),
        ],
      ),
    );
  }

  Widget _words(BuildContext context) {
    final c = context.colors, type = context.type;
    final r = widget.review;
    final byline = reviewByline(r);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (byline != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s2),
            child: Text(
              byline,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.caption.copyWith(color: c.foregroundMuted),
            ),
          ),
        Text(
          r.title ?? 'Review',
          style: type.label.copyWith(
            color: c.foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
        // Ahead of the words it warns about.
        if (r.spoiler == true)
          const Padding(
            padding: EdgeInsets.only(top: Space.s8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SpoilerBadge(),
            ),
          ),
        const SizedBox(height: Space.s8),
        LayoutBuilder(builder: (context, box) => _text(context, box.maxWidth)),
        const SizedBox(height: Space.s8),
        MetaLine([
          if (r.rating != null)
            MetaItem(
              '${r.rating}/10',
              icon: Icons.star_rounded,
              technical: true,
            ),
          if (r.upVotes != null)
            MetaItem(
              compactCount(r.upVotes!),
              icon: Icons.thumb_up_outlined,
              technical: true,
            ),
          if (r.downVotes != null)
            MetaItem(
              compactCount(r.downVotes!),
              icon: Icons.thumb_down_outlined,
              technical: true,
            ),
        ], maxLines: 2),
      ],
    );
  }

  Widget _text(BuildContext context, double width) {
    final c = context.colors, type = context.type;
    final text = (widget.review.content ?? '').trim();
    final style = DefaultTextStyle.of(context).style
        .merge(type.bodySmall.copyWith(color: c.foregroundSecondary));
    final action = _whole ? 'Show less' : 'Read more';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          maxLines: _whole ? null : _lines,
          overflow: _whole ? null : TextOverflow.ellipsis,
          style: style,
        ),
        if (_whole || _cut(context, text, style, width))
          Padding(
            padding: const EdgeInsets.only(top: Space.s4),
            child: TextLink(
              action,
              semanticLabel: '$action of ${widget.review.title ?? 'review'}',
              style: type.bodySmall.copyWith(
                color: c.foreground,
                fontWeight: FontWeight.w600,
              ),
              onTap: _toggle,
            ),
          ),
      ],
    );
  }
}

/// IMDb shares no pictures of its reviewers, so their initial stands in.
class _Initial extends StatelessWidget {
  const _Initial(this.author);

  final String? author;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = author?.trim() ?? '';
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: ControlHeights.standard / 2,
        backgroundColor: c.surfaceInset,
        child: name.isEmpty
            ? Icon(
                Icons.person_outline_rounded,
                size: IconSizes.control,
                color: c.foregroundSecondary,
              )
            : Text(
                name.characters.first.toUpperCase(),
                style: context.type.label.copyWith(
                  color: c.foregroundSecondary,
                ),
              ),
      ),
    );
  }
}
