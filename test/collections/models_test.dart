import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/collections/models.dart';

void main() {
  const places = {
    'a2': CollectionPlace(id: 1, name: 'A', released: '2006-01-01'),
    'a1': CollectionPlace(id: 1, name: 'A', released: '2003-01-01'),
    'a3': CollectionPlace(id: 1, name: 'A'),
    'b1': CollectionPlace(id: 2, name: 'B', released: '2001-01-01'),
  };

  test('films sharing a collection group in release order, undated last', () {
    final split = groupByCollection(
      ['x', 'a3', 'b1', 'a2', 'a1'],
      (id) => id,
      places,
    );
    expect(split.groups.single.name, 'A');
    expect(split.groups.single.items, ['a1', 'a2', 'a3']);
    // One film of a collection is no group.
    expect(split.rest, ['x', 'b1']);
  });

  test('only a past date counts as released', () {
    final now = DateTime(2005);
    expect(places['a1']!.releasedBy(now), isTrue);
    expect(places['a2']!.releasedBy(now), isFalse);
    expect(places['a3']!.releasedBy(now), isFalse);
  });
}
