import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/system_fonts.dart';

void main() {
  test('Han characters take the shapes of the viewer’s language', () {
    String first(String locale) => RegExp(r'Noto Sans CJK (\w+)')
        .firstMatch(fontConfiguration(cache: '/cache', locale: locale))![1]!;
    expect(first('en_US'), 'JP');
    expect(first('zh_CN'), 'SC');
    expect(first('zh_Hant_TW'), 'TC');
    expect(first('zh-HK'), 'TC');
    expect(first('ko_KR'), 'KR');
  });
}
