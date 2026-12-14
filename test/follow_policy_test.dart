import 'package:audiobook/ui/follow_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool visible(double top, double bottom, [double viewport = 800]) =>
      paragraphComfortablyVisible(top: top, bottom: bottom, viewport: viewport);

  test('a paragraph well inside the viewport needs no scroll', () {
    expect(visible(200, 320), isTrue);
  });

  test('near or past an edge it does', () {
    expect(visible(-20, 100), isFalse); // clipped at the top
    expect(visible(10, 120), isFalse); // hugging the top edge
    expect(visible(700, 790), isFalse); // hugging the bottom
    expect(visible(900, 1000), isFalse); // below the fold
  });

  test('a paragraph taller than the screen counts while its start is high', () {
    expect(visible(100, 1000), isTrue);
    expect(visible(500, 1500), isFalse);
    expect(visible(-50, 900), isFalse);
  });

  test('no viewport yet means scroll', () {
    expect(visible(0, 10, 0), isFalse);
  });
}
