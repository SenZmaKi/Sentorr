import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/services.dart';
import '../../../../imdb/images.dart';
import '../../../../imdb/models.dart';
import '../../../../imdb/providers.dart';
import '../../../components/motion.dart';
import '../../../shared/theme/theme.dart';
import 'billboard_info.dart';

/// Where the billboard's pictures come from; tests supply their own.
final billboardImagesProvider = Provider<BillboardImages>(BillboardImages.new);

class BillboardImages {
  const BillboardImages(this._ref);

  final Ref _ref;

  /// [image] decoded [width] pixels wide.
  ImageProvider of(ImdbImage image, int width) => ResizeImage(
    CachedNetworkImageProvider(
      imdbImageUrl(image.url, width: width.toDouble()),
      cacheManager: _ref.read(imageCacheProvider),
    ),
    width: width,
  );

  /// Any other size of [image] already on disk, for when it can't be fetched.
  Future<ImageProvider?> cached(ImdbImage image, int width) async {
    final cache = _ref.read(imageCacheProvider);
    final url = imdbImageUrl(image.url, width: width.toDouble());
    for (final other in imdbImageRenditions(url)) {
      final found = await cache.getFileFromCache(other);
      if (found == null) continue;
      return ResizeImage(FileImage(found.file), width: width);
    }
    return null;
  }
}

/// Artwork of the billboard's title. A picture is shown only once decoded,
/// so changes fade straight from one to the next; the one before gives way
/// to the plain page when the next is slow or there is none.
class BillboardArtwork extends ConsumerStatefulWidget {
  const BillboardArtwork({
    super.key,
    required this.info,
    this.delay = Duration.zero,
  });

  final BillboardInfo? info;

  /// Wait before loading for a new title, for quick changes.
  final Duration delay;

  /// The most pixels across worth decoding beneath the fades.
  static const maxWidth = 1280;

  /// How long the picture before may stand in for one still loading.
  static const patience = Duration(milliseconds: 800);

  @override
  ConsumerState<BillboardArtwork> createState() => _BillboardArtworkState();
}

class _BillboardArtworkState extends ConsumerState<BillboardArtwork> {
  late ImdbTitle? _title = widget.info?.show;
  ImageProvider? _shown;
  Timer? _delay, _giveUp;

  /// The picture last asked for; an earlier one finishing late is dropped.
  (String?, ImdbImage?)? _asked;

  @override
  void didUpdateWidget(BillboardArtwork old) {
    super.didUpdateWidget(old);
    final next = widget.info?.show;
    if (next?.id == old.info?.show.id) return;
    _delay?.cancel();
    if (widget.delay == Duration.zero) {
      _turnTo(next);
    } else {
      _delay = Timer(widget.delay, () => setState(() => _turnTo(next)));
    }
  }

  void _turnTo(ImdbTitle? title) {
    if (title?.id == _title?.id) return;
    _title = title;
    _giveUp?.cancel();
    _giveUp = Timer(BillboardArtwork.patience, () => _show(null));
  }

  @override
  void dispose() {
    _delay?.cancel();
    _giveUp?.cancel();
    super.dispose();
  }

  void _show(ImageProvider? image) {
    if (mounted && image != _shown) setState(() => _shown = image);
  }

  Future<void> _load(ImdbImage? still, ImdbImage? poster, int width) async {
    final asked = _asked;
    bool current() => mounted && asked == _asked;
    final images = ref.read(billboardImagesProvider);
    for (final image in [?still, ?poster]) {
      // A poster is far taller than the space, and only a stand-in.
      final across = image == still ? width : width ~/ 2;
      for (final source in [
        () async => images.of(image, across),
        () => images.cached(image, across),
      ]) {
        final picture = await source();
        if (picture == null) continue;
        if (!current()) return;
        var failed = false;
        await precacheImage(picture, context, onError: (_, _) => failed = true);
        if (!current()) return;
        if (failed) continue;
        _giveUp?.cancel();
        return _show(picture);
      }
    }
    if (!current()) return;
    _giveUp?.cancel();
    _show(null);
  }

  void _ask(int width) {
    final title = _title;
    ImdbImage? still;
    if (title != null) {
      final details = ref.watch(titleDetailsProvider(title.id));
      if (!details.hasValue && !details.hasError) return;
      still = details.value?.backdropCandidate;
    }
    final asked = (title?.id, still);
    if (asked == _asked) return;
    _asked = asked;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && asked == _asked) _load(still, title?.poster, width);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        _ask((box.maxWidth * dpr).ceil().clamp(1, BillboardArtwork.maxWidth));
        final shown = _shown;
        return RepaintBoundary(
          child: AnimatedSwitcher(
            duration: reduceMotion(context) ? Duration.zero : Motion.artwork,
            layoutBuilder: (current, previous) => Stack(
              fit: StackFit.expand,
              children: [if (previous.isNotEmpty) previous.last, ?current],
            ),
            child: shown == null
                ? const SizedBox.expand()
                : Image(
                    key: ValueKey(shown),
                    image: shown,
                    fit: BoxFit.cover,
                    // Faces are usually in the upper part.
                    alignment: const Alignment(0, -0.5),
                    excludeFromSemantics: true,
                  ),
          ),
        );
      },
    );
  }
}
