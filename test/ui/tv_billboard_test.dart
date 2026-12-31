import 'dart:async';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/ui/pages/home/tv/billboard_artwork.dart';
import 'package:sentorr/ui/pages/home/tv/billboard_info.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_imdb.dart';

/// Loads when told to.
class _Picture extends ImageProvider<_Picture> {
  _Picture(this.name);
  final String name;
  final done = Completer<ImageInfo>();

  @override
  Future<_Picture> obtainKey(ImageConfiguration _) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_Picture key, ImageDecoderCallback _) =>
      OneFrameImageStreamCompleter(done.future);
}

class _Pictures implements BillboardImages {
  final asked = <String, _Picture>{};

  @override
  ImageProvider of(ImdbImage image, int width) =>
      asked.putIfAbsent(image.url, () => _Picture(image.url));
  @override
  Future<ImageProvider?> cached(ImdbImage image, int width) async => null;
}

class _Imdb extends FakeImdbRepository {
  final requested = <String>[];

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    requested.add(id);
    return ImdbTitleDetails(
      title: fakeTitle(1),
      credits: ImdbPage(items: const []),
      recommendations: ImdbPage(items: const []),
      images: ImdbPage(items: const []),
      seasons: const [],
    );
  }
}

BillboardInfo _info(String name, {bool poster = true}) => BillboardInfo.title(
  ImdbTitle(
    id: name,
    title: name,
    poster: poster ? ImdbImage(url: name) : null,
  ),
);

void main() {
  late ui.Image pixel;
  late _Pictures pictures;
  late _Imdb imdb;
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester) async {
    pixel = (await tester.runAsync(() => createTestImage(width: 2)))!;
    pictures = _Pictures();
    imdb = _Imdb();
    container = ProviderContainer(
      overrides: [
        billboardImagesProvider.overrideWithValue(pictures),
        imdbRepositoryProvider.overrideWithValue(imdb),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Consumer(
            builder: (_, ref, _) =>
                BillboardArtwork(info: ref.watch(browsedProvider)),
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  void finish(String name) =>
      pictures.asked[name]!.done.complete(ImageInfo(image: pixel.clone()));

  List<String> shown(WidgetTester tester) => [
    for (final image in tester.widgetList<Image>(find.byType(Image)))
      (image.image as _Picture).name,
  ];

  void browse(BillboardInfo info) =>
      container.read(browsedProvider.notifier).show(info);

  testWidgets('tiles passed over load nothing', (tester) async {
    await pump(tester);
    for (final name in ['a', 'b', 'c', 'd']) {
      browse(_info(name));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(container.read(browsedProvider), isNull);
    await settle(tester);
    expect(container.read(browsedProvider)!.id, 'd');
    expect(imdb.requested, ['d']);
    expect(pictures.asked.keys, ['d']);
    finish('d');
    await settle(tester);
    expect(shown(tester), ['d']);
  });

  testWidgets('returning to the tile shown cancels the one passed', (
    tester,
  ) async {
    await pump(tester);
    browse(_info('a'));
    await settle(tester);
    browse(_info('b'));
    browse(_info('a'));
    await settle(tester);
    expect(container.read(browsedProvider)!.id, 'a');
    browse(_info('b'));
    container.read(browsedProvider.notifier).clear();
    await settle(tester);
    expect(container.read(browsedProvider), isNull);
  });

  testWidgets('a picture arriving late never replaces a newer one', (
    tester,
  ) async {
    await pump(tester);
    browse(_info('slow'));
    await settle(tester);
    browse(_info('quick'));
    await settle(tester);
    finish('quick');
    await settle(tester);
    expect(shown(tester), ['quick']);
    finish('slow');
    await settle(tester);
    expect(shown(tester), ['quick']);
  });

  testWidgets('one stays until the next is ready, but not for long', (
    tester,
  ) async {
    await pump(tester);
    browse(_info('a'));
    await settle(tester);
    finish('a');
    await settle(tester);
    browse(_info('b'));
    await settle(tester);
    expect(shown(tester), ['a']);
    await tester.pump(BillboardArtwork.patience);
    await settle(tester);
    expect(shown(tester), isEmpty);
    finish('b');
    await settle(tester);
    expect(shown(tester), ['b']);
  });

  testWidgets('without artwork, or when it fails, the page stays plain', (
    tester,
  ) async {
    await pump(tester);
    browse(_info('a'));
    await settle(tester);
    finish('a');
    await settle(tester);
    browse(_info('none', poster: false));
    await settle(tester);
    await settle(tester);
    expect(shown(tester), isEmpty);
    browse(_info('broken'));
    await settle(tester);
    pictures.asked['broken']!.done.completeError('404');
    await settle(tester);
    expect(shown(tester), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
