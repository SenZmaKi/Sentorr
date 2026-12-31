import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/images.dart';
import '../../../titles/person.dart';
import '../../components/app_image.dart';
import '../../components/artwork_frame.dart';
import '../../shared/theme/theme.dart';

/// One photo at a time, whole, with the rest a step away: arrow keys, the
/// buttons or a swipe. Nearing the last one fetched brings more.
Future<void> showPhoto(BuildContext context, String personId, int index) =>
    showDialog<void>(
      context: context,
      barrierColor: OverlayColors.artworkBase,
      builder: (context) => _PhotoViewer(personId, index),
    );

class _PhotoViewer extends ConsumerStatefulWidget {
  const _PhotoViewer(this.personId, this.index);

  final String personId;
  final int index;

  @override
  ConsumerState<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends ConsumerState<_PhotoViewer> {
  late int _index = widget.index;

  void _go(int by) {
    final photos = ref.read(personPhotosProvider(widget.personId));
    final to = _index + by;
    if (to < 0 || to >= photos.items.length) return;
    setState(() => _index = to);
    if (to >= photos.items.length - 3) {
      ref.read(personPhotosProvider(widget.personId).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = ref.watch(personPhotosProvider(widget.personId));
    if (_index >= photos.items.length) return const SizedBox.shrink();
    final photo = photos.items[_index];
    final size = MediaQuery.sizeOf(context);
    final url = imdbImageUrl(
      photo.url,
      width: size.width * MediaQuery.devicePixelRatioOf(context),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
      },
      child: Focus(
        autofocus: true,
        child: ImageOverlayContext(
          child: SafeArea(
            child: GestureDetector(
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v != 0) _go(v < 0 ? 1 : -1);
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: url,
                    fallbackUrls: imdbImageRenditions(url),
                    fit: BoxFit.contain,
                    semanticLabel: 'Photo ${_index + 1}',
                  ),
                  Positioned(
                    left: Space.s16,
                    top: Space.s16,
                    child: OverlayBadge(
                      '${_index + 1} of ${photos.total ?? photos.items.length}',
                      technical: true,
                    ),
                  ),
                  Positioned(
                    right: Space.s16,
                    top: Space.s16,
                    child: OverlayIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  if (_index > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(Space.s16),
                        child: OverlayIconButton(
                          icon: Icons.chevron_left_rounded,
                          tooltip: 'Previous photo',
                          onPressed: () => _go(-1),
                        ),
                      ),
                    ),
                  if (_index < photos.items.length - 1)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.all(Space.s16),
                        child: OverlayIconButton(
                          icon: Icons.chevron_right_rounded,
                          tooltip: 'Next photo',
                          onPressed: () => _go(1),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
