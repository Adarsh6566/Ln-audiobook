import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../library/library.dart';
import '../reader/custom_fonts.dart';
import '../reader/utterances.dart';
import '../reader/reader_controller.dart';
import '../services/app_services.dart';
import '../text/telugu.dart';
import 'chapter_status.dart';
import 'playback_log_screen.dart';
import 'reader_typography.dart';
import 'theme.dart';
import 'voice_lab_screen.dart';
import 'widgets/chapter_index_list.dart';
import 'widgets/chapter_view.dart';
import 'widgets/sleep_sheet.dart';
import 'widgets/speed_sheet.dart';
import 'voices_screen.dart';
import 'widgets/status_strip.dart';
import 'widgets/text_settings_sheet.dart';

/// Width at which the chapter list becomes a permanent left pane.
const readerWideBreakpoint = 840.0;

/// The listening screen: chapter text with the spoken sentence highlighted,
/// and the transport controls. Distraction-free mode hides every control
/// except a small play and exit pill.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _reader = AppServices.instance.reader;
  bool _focus = false;

  @override
  void dispose() {
    if (_focus) _setSystemBars(visible: true);
    super.dispose();
  }

  /// Distraction-free mode: also hide the phone's status and navigation bars.
  /// Phone only, awaiting device verification; harmless elsewhere.
  void _setSystemBars({required bool visible}) {
    if (!Platform.isAndroid) return;
    SystemChrome.setEnabledSystemUIMode(
      visible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    );
  }

  void _setFocus(bool on) {
    if (on == _focus) return;
    setState(() => _focus = on);
    _setSystemBars(visible: !on);
  }

  @override
  Widget build(BuildContext context) {
    // Text settings and fonts change from the menu: redraw when they do.
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppServices.instance.settings,
        AppServices.instance.fonts,
      ]),
      builder: (context, _) => _keyboardShortcuts(),
    );
  }

  Widget _keyboardShortcuts() {
    // With a keyboard (on a laptop): Space plays or pauses, ← and → step a
    // sentence, Shift+← and Shift+→ change chapter, ↑ and ↓ change speed,
    // + and - change text size, F toggles distraction-free mode.
    final settings = AppServices.instance.settings;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _reader.togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _skipSentence(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _skipSentence(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true):
            _reader.previousChapter,
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true):
            _reader.nextChapter,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _stepSpeed(1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _stepSpeed(-1),
        const SingleActivator(LogicalKeyboardKey.equal): () =>
            settings.update(textSize: settings.textSize + 2),
        const SingleActivator(LogicalKeyboardKey.minus): () =>
            settings.update(textSize: settings.textSize - 2),
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            _setFocus(!_focus),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _setFocus(false),
      },
      child: Focus(autofocus: true, child: _screen()),
    );
  }

  /// Sentence step from anywhere (buttons, keyboard): the first skip also
  /// retires the one-time "Tap ‹ › to skip a sentence" hint.
  void _skipSentence(int delta) {
    final settings = AppServices.instance.settings;
    if (!settings.seenSentenceHint) {
      settings.update(seenSentenceHint: true);
    }
    _reader.skipSentence(delta);
  }

  void _stepSpeed(int direction) {
    final s = AppServices.instance;
    final now = s.speed;
    var next = readerSpeeds.first;
    for (final speed in readerSpeeds) {
      if (direction > 0 && speed > now) {
        next = speed;
        break;
      }
      if (direction < 0 && speed < now) next = speed;
    }
    s.setSpeed(next);
  }

  Widget _screen() {
    return ListenableBuilder(
      listenable: _reader,
      builder: (context, _) {
        final book = _reader.book;
        final ch = _reader.chapter;
        final settings = AppServices.instance.settings;
        // Reader backgrounds are independent of the app theme.
        final palette = readerPaletteFor(settings.readerBackground);
        final base = Theme.of(context);
        // Wide desktop/tablet layout (this is the Windows path): the
        // breakpoint comes from width only, never from the platform.
        final wide = MediaQuery.sizeOf(context).width >= readerWideBreakpoint;
        final muted = palette.text.withValues(alpha: 0.7);
        return Theme(
          data: base.copyWith(
            scaffoldBackgroundColor: palette.background,
            appBarTheme: base.appBarTheme.copyWith(
              backgroundColor: palette.background,
              foregroundColor: palette.text,
              titleTextStyle: display(
                base.textTheme.titleLarge,
                size: 22,
              ).copyWith(color: palette.text),
            ),
            iconTheme: base.iconTheme.copyWith(color: palette.text),
          ),
          child: Scaffold(
            appBar: _focus
                ? null
                : _topBar(context, book, ch, palette, muted, wide),
            body: Stack(
              children: [
                Positioned.fill(child: _body(context, book, ch, palette, wide)),
                if (_focus)
                  _FocusPill(reader: _reader, onExit: () => _setFocus(false)),
              ],
            ),
            bottomNavigationBar: _focus
                ? null
                : _Controls(reader: _reader, onFocus: () => _setFocus(true)),
          ),
        );
      },
    );
  }

  /// Clean top bar: close, title, chapter index, text settings, overflow.
  PreferredSizeWidget _topBar(
    BuildContext context,
    Book? book,
    LoadedChapter? ch,
    ReaderPalette palette,
    Color muted,
    bool wide,
  ) {
    final base = Theme.of(context);
    return AppBar(
      leading: IconButton(
        tooltip: 'Close',
        icon: const Icon(Icons.keyboard_arrow_down_rounded),
        onPressed: () => Navigator.maybePop(context),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(book?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
          if (ch != null)
            Text(
              ch.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: base.textTheme.bodySmall?.copyWith(color: muted),
            ),
        ],
      ),
      actions: [
        // Narrow layout only: on wide screens the chapter list is always
        // visible in the left pane.
        if (!wide)
          IconButton(
            tooltip: 'Chapters',
            icon: const Icon(Icons.format_list_numbered_rounded),
            onPressed: book == null ? null : () => _showChapters(context),
          ),
        IconButton(
          tooltip: 'Text settings',
          icon: const Icon(Icons.text_fields),
          onPressed: () => TextSettingsSheet.show(context),
        ),
        if (book != null)
          PopupMenuButton<String>(
            onSelected: (v) => _onMenu(context, v, book),
            itemBuilder: (_) => [
              _item('focus', Icons.fullscreen, 'Distraction-free'),
              _item('voice', Icons.record_voice_over_outlined, 'Voice'),
              CheckedPopupMenuItem(
                value: 'continuous',
                checked: book.continuous,
                child: const Text('Continue to next chapter'),
              ),
              _item('sleep', Icons.bedtime_outlined, 'Sleep timer'),
              _item('keys', Icons.keyboard_outlined, 'Keyboard shortcuts'),
              _item('report', Icons.flag_outlined, 'Report a problem'),
            ],
          ),
      ],
    );
  }

  PopupMenuItem<String> _item(String value, IconData icon, String label) =>
      PopupMenuItem(
        value: value,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(label),
        ),
      );

  Widget _body(
    BuildContext context,
    Book? book,
    LoadedChapter? ch,
    ReaderPalette palette,
    bool wide,
  ) {
    final column = _readingColumn(context, ch, palette.text);
    if (!wide || book == null || _focus) return column;
    // Wide layout: fixed-width chapter list on the left, the reading column
    // on the right. Both rebuild from the same outer ListenableBuilder.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 320,
          child: ReaderChapterList(
            book: book,
            reader: _reader,
            heading: 'Chapters (${book.chapters.length})',
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: column),
      ],
    );
  }

  /// The reading column: hairline progress, voice hint, chapter text with a
  /// short fade between chapters.
  Widget _readingColumn(
    BuildContext context,
    LoadedChapter? ch,
    Color textColor,
  ) {
    return Column(
      children: [
        if (!_focus) const ReaderProgressBar(),
        if (!_focus) _VoiceHint(reader: _reader),
        Expanded(
          child: ch == null
              ? const Center(child: CircularProgressIndicator())
              : AnimatedSwitcher(
                  // Subtle: a quick cross-fade, none under reduced motion.
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : AppMotion.fast,
                  child: _chapterText(context, ch, textColor),
                ),
        ),
      ],
    );
  }

  Widget _chapterText(BuildContext context, LoadedChapter ch, Color textColor) {
    final services = AppServices.instance;
    final typo = ReaderTypography.from(services.settings, services.fonts);
    // An imported face is registered once; until it is ready (or if it
    // fails) the default face is drawn, and the screen redraws on arrival.
    final fontId = customFontId(services.settings.readerFont);
    if (fontId.isNotEmpty) services.fonts.ensureLoaded(fontId);
    return ChapterView(
      key: ValueKey('chapter-${ch.index}'),
      chapter: ch,
      listenable: _reader,
      sentence: () => _reader.sentence,
      typography: typo,
      textColor: textColor,
      footer: _ChapterFooter(reader: _reader),
      onParagraphTap: (pi) {
        HapticFeedback.selectionClick();
        _reader.jumpTo(ch.index, ch.paragraphStarts[pi]);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Jumping to that paragraph…'),
            duration: Duration(seconds: 1),
          ),
        );
      },
    );
  }

  void _onMenu(BuildContext context, String value, Book book) {
    switch (value) {
      case 'focus':
        _setFocus(true);
      case 'voice':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const VoicesScreen(perBook: true)),
        );
      case 'sleep':
        SleepSheet.show(context);
      case 'continuous':
        _reader.setContinuous(!book.continuous);
      case 'keys':
        showDialog<void>(
          context: context,
          builder: (c) => const AlertDialog(
            title: Text('Keyboard shortcuts'),
            content: Text(
              'Space: play / pause\n'
              '← →: previous / next sentence\n'
              'Shift + ← →: previous / next chapter\n'
              '↑ ↓: playback speed\n'
              '+ −: text size\n'
              'F: distraction-free (Esc to leave)',
            ),
          ),
        );
      case 'report':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PlaybackLogScreen()),
        );
    }
  }

  /// The chapter list as a sheet. It sits over the reader, so nothing about
  /// the current chapter or place changes until another chapter is chosen.
  void _showChapters(BuildContext context) {
    final book = _reader.book!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (c) => SizedBox(
        height: MediaQuery.sizeOf(c).height * 0.85,
        child: ReaderChapterList(
          book: book,
          reader: _reader,
          heading: 'Chapters (${book.chapters.length})',
          onChosen: () => Navigator.pop(c),
        ),
      ),
    );
  }
}

/// The book's chapters (lazy and searchable, via [ChapterIndexList]) for the
/// reader's sheet and wide pane. Opens scrolled to the current chapter.
class ReaderChapterList extends StatefulWidget {
  final Book book;
  final ReaderController reader;
  final String heading;

  /// Called before a different chapter is opened (the sheet closes itself).
  final VoidCallback? onChosen;

  const ReaderChapterList({
    super.key,
    required this.book,
    required this.reader,
    required this.heading,
    this.onChosen,
  });

  @override
  State<ReaderChapterList> createState() => _ReaderChapterListState();
}

class _ReaderChapterListState extends State<ReaderChapterList> {
  final _list = GlobalKey<ChapterIndexListState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _list.currentState?.scrollToChapter(widget.book.chapterIndex),
    );
  }

  Future<void> _open(int i) async {
    final book = widget.book;
    final reader = widget.reader;
    widget.onChosen?.call();
    // The chapter playing carries on; others start at their bookmark, after
    // asking if something is playing.
    if (reader.isCurrent(book, i)) return;
    if (!await confirmSwitch(context, book.chapters[i].title)) return;
    // Playing stays playing at the new chapter; a paused reader stays paused.
    await reader.listenTo(book, i, autoplay: reader.isRunning);
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final reader = widget.reader;
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) => ChapterIndexList(
        key: _list,
        book: book,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            widget.heading,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        markRead: true,
        statusOf: (i) => chapterStatus(book, i, reader),
        isPlaying: (i) => reader.isCurrent(book, i) && reader.isRunning,
        onOpen: _open,
      ),
    );
  }
}

/// End of the chapter text: previous and next chapter, one tap away.
class _ChapterFooter extends StatelessWidget {
  final ReaderController reader;

  const _ChapterFooter({required this.reader});

  @override
  Widget build(BuildContext context) {
    final book = reader.book;
    final index = reader.chapter?.index ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton.icon(
            onPressed: index > 0 ? reader.previousChapter : null,
            icon: const Icon(Icons.chevron_left),
            label: const Text('Previous chapter'),
          ),
          TextButton.icon(
            onPressed: book != null && index + 1 < book.chapters.length
                ? reader.nextChapter
                : null,
            icon: const Icon(Icons.chevron_right),
            label: const Text('Next chapter'),
            iconAlignment: IconAlignment.end,
          ),
        ],
      ),
    );
  }
}

/// Distraction-free mode's only controls: play or pause, and a way out.
class _FocusPill extends StatelessWidget {
  final ReaderController reader;
  final VoidCallback onExit;

  const _FocusPill({required this.reader, required this.onExit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      right: 8,
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.85),
        shape: const StadiumBorder(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StreamBuilder<PlayerState>(
              stream: AppServices.instance.player.playerStateStream,
              builder: (context, snap) {
                final playing =
                    (snap.data?.playing ?? false) &&
                    snap.data?.processingState != ProcessingState.completed;
                return IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  icon: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                  onPressed: reader.togglePlay,
                );
              },
            ),
            IconButton(
              tooltip: 'Show controls',
              icon: const Icon(Icons.fullscreen_exit),
              onPressed: onExit,
            ),
          ],
        ),
      ),
    );
  }
}

/// Says so when the chapter's language and the narrator's don't match: an
/// English voice can't read Telugu (it stays silent rather than crash), and
/// a Telugu voice reads English badly.
class _VoiceHint extends StatelessWidget {
  final ReaderController reader;

  const _VoiceHint({required this.reader});

  @override
  Widget build(BuildContext context) {
    final ch = reader.chapter;
    if (ch == null) return const SizedBox.shrink();
    final lang = AppServices.instance.voice.voice.lang;
    final share = teluguShare([for (final p in ch.paragraphs) ...p.sentences]);
    final String text;
    if (lang != 'te' && share > 0.2) {
      text =
          'This chapter is in Telugu, which the current voice cannot read. '
          'Choose a Telugu voice.';
    } else if (lang == 'te' && share < 0.05) {
      text =
          'This chapter is in English. A Telugu voice reads it poorly; '
          'choose an English voice.';
    } else {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.translate, color: theme.colorScheme.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: theme.colorScheme.onTertiaryContainer),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const VoiceLabScreen()),
              ),
              child: const Text('Voices'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Transport sheet. Collapsible: the drag handle (or a swipe down)
/// collapses to a compact row (scrubber + play); tapping re-expands.
/// Flat surface with a hairline edge: no shadow, no gradient.
class _Controls extends StatefulWidget {
  final ReaderController reader;
  final VoidCallback onFocus;

  const _Controls({required this.reader, required this.onFocus});

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  bool _collapsed = false;

  void _toggle() => setState(() => _collapsed = !_collapsed);

  void _skip(int delta) {
    HapticFeedback.selectionClick();
    final settings = AppServices.instance.settings;
    if (!settings.seenSentenceHint) {
      settings.update(seenSentenceHint: true);
    }
    widget.reader.skipSentence(delta);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHigh,
      shape: Border(
        top: BorderSide(color: theme.colorScheme.outlineVariant, width: 0.5),
      ),
      child: SafeArea(
        top: false,
        // On a wide window the transport keeps a phone-like width.
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _handle(theme, onTap: _toggle),
                  const StatusStrip(),
                  if (_collapsed)
                    Row(
                      children: [
                        Expanded(child: _Scrubber(reader: widget.reader)),
                        _PlayButton(reader: widget.reader),
                      ],
                    )
                  else ...[
                    _Scrubber(reader: widget.reader),
                    const SizedBox(height: 4),
                    if (!AppServices.instance.settings.seenSentenceHint)
                      _SentenceHint(
                        onClose: () => AppServices.instance.settings.update(
                          seenSentenceHint: true,
                        ),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: 'Previous chapter',
                          icon: const Icon(Icons.skip_previous),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.reader.previousChapter();
                          },
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Previous sentence',
                          iconSize: 30,
                          icon: const Icon(Icons.chevron_left),
                          onPressed: () => _skip(-1),
                        ),
                        _PlayButton(reader: widget.reader),
                        IconButton.filledTonal(
                          tooltip: 'Next sentence',
                          iconSize: 30,
                          icon: const Icon(Icons.chevron_right),
                          onPressed: () => _skip(1),
                        ),
                        IconButton(
                          tooltip: 'Next chapter',
                          icon: const Icon(Icons.skip_next),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.reader.nextChapter();
                          },
                        ),
                      ],
                    ),
                    _QuickActions(
                      reader: widget.reader,
                      onFocus: widget.onFocus,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Small centred drag pill: tap toggles, swipe down collapses.
  Widget _handle(ThemeData theme, {required VoidCallback onTap}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 200) {
          setState(() => _collapsed = true);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}

/// One-time inline hint shown until the first sentence skip.
class _SentenceHint extends StatelessWidget {
  final VoidCallback onClose;

  const _SentenceHint({required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              'Tap ‹ › to skip a sentence',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

/// The hero play/pause button, shared by the full and collapsed sheets.
class _PlayButton extends StatelessWidget {
  final ReaderController reader;

  const _PlayButton({required this.reader});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return StreamBuilder<PlayerState>(
      stream: s.player.playerStateStream,
      builder: (context, snap) {
        final state = snap.data;
        final playing =
            (state?.playing ?? false) &&
            state?.processingState != ProcessingState.completed;
        // 44 + 2x14 padding = the 72 dp hero target.
        return IconButton.filled(
          iconSize: 44,
          padding: const EdgeInsets.all(14),
          tooltip: playing ? 'Pause' : 'Play',
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          onPressed: () {
            HapticFeedback.selectionClick();
            reader.togglePlay();
          },
        );
      },
    );
  }
}

/// Chapter scrubber: sentence ticks, position count, and a floating preview
/// of the sentence under the thumb while dragging.
class _Scrubber extends StatefulWidget {
  final ReaderController reader;

  const _Scrubber({required this.reader});

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final reader = widget.reader;
    final ch = reader.chapter;
    final total = ch?.utterances.length ?? 0;
    if (total == 0) return const SizedBox.shrink();
    final max = (total - 1).toDouble();
    final value = (_drag ?? reader.sentence.toDouble()).clamp(0.0, max);
    final preview = ch!.utterances[value.round()].text;
    // Honest approximation: speech runs ~13 chars/sec, so the time left is
    // guessed from the characters still to speak. Always prefixed with ~.
    var chars = 0;
    for (var i = reader.sentence.clamp(0, total - 1); i < total; i++) {
      chars += ch.utterances[i].text.length;
    }
    final seconds = chars / 13;
    final eta = seconds / 60 >= 1
        ? '~${(seconds / 60).round()} min left'
        : '~${seconds.round()} sec left';
    return Row(
      children: [
        Expanded(
          child: Slider(
            min: 0,
            max: max,
            divisions: total > 1 ? total - 1 : null,
            value: value,
            label: preview.length > 60
                ? '${preview.substring(0, 60)}…'
                : preview,
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              setState(() => _drag = null);
              reader.jumpTo(ch.index, v.round());
            },
          ),
        ),
        const SizedBox(width: 4),
        Text(
          'Sentence ${reader.sentence + 1} of $total · $eta',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Tonal chips: speed (slider sheet), distraction-free mode, the
/// voice name, and save-this-place (filled bookmark when this chapter
/// already has a saved position).
class _QuickActions extends StatelessWidget {
  final ReaderController reader;
  final VoidCallback onFocus;

  const _QuickActions({required this.reader, required this.onFocus});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([s.settings, s.voice, reader]),
      builder: (context, _) {
        final book = reader.book;
        final current = reader.chapter?.index ?? book?.chapterIndex;
        final marked =
            book != null && current != null && book.marks.containsKey(current);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (reader.sleepActive) ...[
                ActionChip(
                  avatar: const Icon(Icons.bedtime_outlined, size: 18),
                  label: _SleepLeft(reader: reader),
                  onPressed: () => SleepSheet.show(context),
                ),
                const SizedBox(width: 8),
              ],
              ActionChip(
                avatar: const Icon(Icons.speed, size: 18),
                label: Text('${s.speed}×'),
                onPressed: () => SpeedSheet.show(context),
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.fullscreen, size: 18),
                label: const Text('Focus'),
                onPressed: onFocus,
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.record_voice_over_outlined, size: 18),
                label: Text(s.voice.voice.name),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const VoiceLabScreen()),
                ),
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: Icon(
                  marked ? Icons.bookmark : Icons.bookmark_border,
                  size: 18,
                ),
                label: const Text('Save'),
                onPressed: book == null
                    ? null
                    : () async {
                        HapticFeedback.selectionClick();
                        await reader.savePosition();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Bookmark saved.'),
                              duration: Duration(seconds: 1),
                            ),
                          );
                        }
                      },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Countdown text on the sleep chip, refreshed every second.
class _SleepLeft extends StatefulWidget {
  final ReaderController reader;

  const _SleepLeft({required this.reader});

  @override
  State<_SleepLeft> createState() => _SleepLeftState();
}

class _SleepLeftState extends State<_SleepLeft> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(seconds: 1),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.reader.sleepRemaining;
    return Text(
      widget.reader.sleepAtChapterEnd
          ? 'End of chapter'
          : left == null
          ? 'Sleep'
          : formatCountdown(left),
    );
  }
}
