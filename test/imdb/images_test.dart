import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/images.dart';

void main() {
  test('renditions list the other sizes of an image, nearest first', () {
    const url = 'https://m.media-amazon.com/images/M/a._V1_QL75_UX720_.jpg';
    final others = imdbImageRenditions(url);
    expect(others, isNot(contains(url)));
    expect(others.first, contains('_UX540_'));
    expect(others, hasLength(7));
  });
}
