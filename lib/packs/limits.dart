/// Hard caps for packs (requirements Section 10.3). Constants, not settings:
/// a pack must never be able to raise them.
library;

const int maxPackBytes = 5 * 1024 * 1024;
const int maxSvgBytes = 15 * 1024;
const int maxFontBytes = 2 * 1024 * 1024;
const int maxPackFiles = 64;
const int maxPhraseLength = 80;
const int maxPhraseEntries = 2000;
const int maxPathLength = 100;
const int maxCovers = 50;

/// File extensions a pack may contain.
const Set<String> allowedExtensions = {'json', 'svg', 'png', 'ttf', 'otf'};
