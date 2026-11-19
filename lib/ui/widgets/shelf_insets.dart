/// Shelf bottom-inset helper.
///
/// [ShelfInsets] lives in ui/theme.dart next to the other shell tokens;
/// import this shim from shelf widgets so call sites read consistently.
/// If the token ever moves, re-point this single export.
library;

export '../theme.dart' show ShelfInsets;
