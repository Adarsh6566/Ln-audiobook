/// When the reader should scroll to keep the spoken paragraph in view.
/// Pure so it can be tested without a render tree.
library;

/// True when a paragraph spanning [top]..[bottom] (in the viewport's own
/// coordinates, 0 = top edge) is already comfortably on screen, so the
/// auto-scroll should leave the page alone. Scrolling on every paragraph
/// makes the text jump under the reader's eyes; this only moves it when the
/// spoken text nears an edge.
///
/// A paragraph taller than most of the viewport counts as visible while its
/// start is in the upper half.
bool paragraphComfortablyVisible({
  required double top,
  required double bottom,
  required double viewport,
}) {
  if (viewport <= 0) return false;
  if (bottom - top > viewport * 0.8) {
    return top >= 0 && top <= viewport * 0.5;
  }
  return top >= viewport * 0.05 && bottom <= viewport * 0.9;
}
