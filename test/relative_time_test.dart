import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/l10n/app_strings.dart';

void main() {
  const en = S(false);
  const zh = S(true);

  test('relative time in English', () {
    expect(en.relativeTime(const Duration(seconds: 20)), 'now');
    expect(en.relativeTime(const Duration(minutes: 25)), 'in 25 min');
    expect(en.relativeTime(const Duration(minutes: 85)), 'in 1 h 25 min');
    expect(en.relativeTime(const Duration(hours: 5, minutes: 10)), 'in 5 h');
    expect(en.relativeTime(const Duration(days: 1, hours: 2)), 'in 1 day');
    expect(en.relativeTime(const Duration(days: 3)), 'in 3 days');
    expect(en.relativeTime(const Duration(minutes: -7)), '7 min ago');
  });

  test('relative time in Chinese', () {
    expect(zh.relativeTime(const Duration(minutes: 25)), '25分钟后');
    expect(zh.relativeTime(const Duration(minutes: -90)), '1小时30分钟前');
    expect(zh.relativeTime(const Duration(days: 2)), '2天后');
  });
}
