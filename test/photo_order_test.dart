/// Drag-reorder keeps the photo order the user set: moving an item must
/// land exactly where it was dropped, with no off-by-one from the old
/// onReorder index adjustment (issue #12).
library;

import 'package:audiobook/ui/photo_import_screen.dart' show movePhoto;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('moving down shifts the item to the dropped position', () {
    final list = ['a', 'b', 'c', 'd'];
    movePhoto(list, 0, 2);
    expect(list, ['b', 'c', 'a', 'd']);
  });

  test('moving up shifts the item to the dropped position', () {
    final list = ['a', 'b', 'c', 'd'];
    movePhoto(list, 3, 0);
    expect(list, ['d', 'a', 'b', 'c']);
  });

  test('moving to the same place is a no-op', () {
    final list = ['a', 'b', 'c'];
    movePhoto(list, 1, 1);
    expect(list, ['a', 'b', 'c']);
  });

  test('moving to the end lands last', () {
    // The framework already adjusted the drop index for the removed item,
    // so the last slot is length - 1, never length.
    final list = ['a', 'b', 'c'];
    movePhoto(list, 0, 2);
    expect(list, ['b', 'c', 'a']);
  });

  test('a two-item swap works both ways', () {
    final list = ['a', 'b'];
    movePhoto(list, 0, 1);
    expect(list, ['b', 'a']);
    movePhoto(list, 1, 0);
    expect(list, ['a', 'b']);
  });
}
