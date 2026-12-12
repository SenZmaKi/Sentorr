import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/watching/title_codec.dart';

void main() {
  test('a malformed poster size keeps the title and its artwork', () {
    final title = titleFromJson({
      'id': 'tt1',
      'title': 'Movie',
      'poster': {
        'url': 'https://example.com/p.jpg',
        'width': '300',
        'height': 1.5,
      },
    });
    expect(title?.id, 'tt1');
    expect(title?.poster?.url, 'https://example.com/p.jpg');
    expect(title?.poster?.width, isNull);
    expect(title?.poster?.height, isNull);
  });
}
