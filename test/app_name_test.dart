import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/app_name.dart';

void main() {
  test('localized product names', () {
    expect(nameForLocale(const Locale('zh', 'CN')), '月律');
    expect(nameForLocale(const Locale('zh', 'TW')), '月律');
    expect(nameForLocale(const Locale('en', 'US')), 'Lunote');
  });
}
