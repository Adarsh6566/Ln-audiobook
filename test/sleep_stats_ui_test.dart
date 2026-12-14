import 'package:audiobook/ui/stats_screen.dart';
import 'package:audiobook/ui/widgets/sleep_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('countdown formatting', () {
    expect(formatCountdown(const Duration(minutes: 4, seconds: 9)), '4:09');
    expect(formatCountdown(const Duration(hours: 1, minutes: 5, seconds: 9)),
        '1:05:09');
    expect(formatCountdown(Duration.zero), '0:00');
  });

  test('listening time formatting', () {
    expect(formatListening(42), '42s');
    expect(formatListening(600), '10 min');
    expect(formatListening(3 * 3600 + 5 * 60), '3h 5m');
  });

  test('sleep presets are 15, 30, 45 and 60 minutes', () {
    expect(sleepPresets, [15, 30, 45, 60]);
  });
}
