import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../library/library.dart';
import '../reader/custom_fonts.dart';
import '../reader/reader_controller.dart';
import '../reader/utterances.dart';
import '../services/app_services.dart';
import '../text/sentences.dart';
import '../text/telugu.dart';
import 'chapter_status.dart';
import 'playback_log_screen.dart';
import 'reader_typography.dart';
import 'theme.dart';
import 'voice_lab_screen.dart';
import 'widgets/sentence_text.dart';
import 'widgets/sleep_sheet.dart';
import 'widgets/speed_sheet.dart';
import 'voices_screen.dart';
import 'widgets/status_strip.dart';
import 'widgets/text_settings_sheet.dart';

/// The listening screen: chapter text with the spoken sentence highlighted,
/// and the transport controls.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _reader = AppServices.instance.reader;
  final _paragraphKeys = <int, GlobalKey>{};
  int? _scrolledToChapter;
  int? _scrolledToParagraph;
  DateTime _userScrolledAt = DateTime(2000);

  @override
  void initState() {
    super.initState();
    _reader.addListener(_followSentence);
  }

  @override
  void dispose() {
    _reader.removeListener(_followSentence);
    super.dispose();
  }

  /// Keeps the spoken paragraph on screen, unless you scrolled recently.
  void _followSentence() {
    final ch = _reader.chapter;
    if (ch == null || ch.utterances.isEmpty) return;
    final paragraph =
        ch.utterances[_reader.sentence.clamp(0, ch.utterances.length - 1)].paragraph;
    if (ch.index == _scrolledToChapter && paragraph == _scrolledToParagraph) return;
    if (DateTime.now().difference(_userScrolledAt) < const Duration(seconds: 6)) return;
    _scrolledToChapter = ch.index;
    _scrolledToParagraph = paragraph;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _paragraphKeys[paragraph]?.currentContext;
      if (ctx != null) {
        // Reduced motion: jump instantly instead of animating the scroll.
        final instant = MediaQuery.disableAnimationsOf(ctx);
        Scrollable.ensureVisible(ctx,
            alignment: 0.3,
            duration:
                instant ? Duration.zero : const Duration(milliseconds: 300));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The text size changes from the menu: redraw the chapter when it does.
    return ListenableBuilder(
      listenable: Listenable.merge(
          [AppServices.instance.settings, AppServices.instance.fonts]),
      builder: (context, _) => _keyboardShortcuts(),
    );
  }

  Widget _keyboardShortcuts() {
    // With a keyboard (on a laptop): Space plays or pauses, ← and → step a
    // sentence, Shift+← and Shift+→ change chapter, ↑ and ↓ change speed,
    // + and - change text size.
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
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _stepSpeed(-1),
        const SingleActivator(LogicalKeyboardKey.equal): () =>
            settings.update(textSize: settings.textSize + 2),
        const SingleActivator(LogicalKeyboardKey.minus): () =>
            settings.update(textSize: settings.textSize - 2),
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
        final wide = MediaQuery.sizeOf(context).width >= 840;
        return Theme(
          data: base.copyWith(
            scaffoldBackgroundColor: palette.background,
            appBarTheme: base.appBarTheme.copyWith(
              backgroundColor: palette.background,
              titleTextStyle: display(base.textTheme.titleLarge, size: 22)
                  .copyWith(color: palette.text),
            ),
          ),
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                onPressed: () => Navigator.maybePop(context),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(book?.title ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (ch != null)
                    Text(ch.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: base.textTheme.bodySmall
                            ?.copyWith(color: palette.text.withValues(alpha: 0.75))),
                ],
              ),
              actions: [
                // Narrow layout only: on wide screens the chapter list is
                // always visible in the left pane.
                if (!wide)
                  IconButton(
                    tooltip: 'Chapters',
                    icon: const Icon(Icons.list),
                    onPressed: book == null ? null : () => _showChapters(context),
                  ),
                if (book != null)
                  PopupMenuButton<String>(
                    onSelected: (v) => _onMenu(context, v, book),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'text',
                        child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.text_fields),
                            title: Text('Text settings')),
                      ),
                      const PopupMenuItem(
                        value: 'voice',
                        child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.record_voice_over_outlined),
                            title: Text('Voice')),
                      ),
                      CheckedPopupMenuItem(
                        value: 'continuous',
                        checked: book.continuous,
                        child: const Text('Continue to next chapter'),
                      ),
                      const PopupMenuItem(
                        value: 'sleep',
                        child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.bedtime_outlined),
                            title: Text('Sleep timer')),
                      ),
                      const PopupMenuItem(
                        value: 'keys',
                        child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.keyboard_outlined),
                            title: Text('Keyboard shortcuts')),
                      ),
                      const PopupMenuItem(
                        value: 'report',
                        child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.flag_outlined),
                            title: Text('Report a problem')),
                      ),
                    ],
                  ),
              ],
            ),
            body: LayoutBuilder(
              builder: (context, constraints) {
                // Narrow phone layout, pixel-identical to before.
                if (constraints.maxWidth < 840 || book == null) {
                  return _readingColumn(context, ch, palette.text);
                }
                // Wide layout: fixed-width chapter list on the left, the
                // unchanged reading column on the right. Both rebuild from
                // the same outer ReaderController ListenableBuilder.
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _chapterPane(context, book),
                    const VerticalDivider(width: 1),
                    Expanded(
                        child: _readingColumn(context, ch, palette.text)),
                  ],
                );
              },
            ),
            bottomNavigationBar:
                _Controls(reader: _reader, userScrolledAt: _userScrolledAt),
          ),
        );
      },
    );
  }

  /// The reading column: hairline progress, voice hint, chapter text with
  /// a 24 dp gradient fade pinned above the controls sheet, back-to-current
  /// pill. Shared unchanged by the phone and wide layouts.
  Widget _readingColumn(
      BuildContext context, LoadedChapter? ch, Color textColor) {
    // The fade melts the text into the controls sheet colour.
    final sheet = Theme.of(context).colorScheme.surfaceContainerHigh;
    return Column(
      children: [
        const ReaderProgressBar(),
        _VoiceHint(reader: _reader),
        Expanded(
          child: ch == null
              ? const Center(child: CircularProgressIndicator())
              : Stack(
                  children: [
                    NotificationListener<UserScrollNotification>(
                      onNotification: (_) {
                        _userScrolledAt = DateTime.now();
                        return false;
                      },
                      child: _chapterText(context, ch, textColor),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: Container(
                          height: 24,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                sheet.withValues(alpha: 0),
                                sheet,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        if (ch != null && _recentlyScrolledAway())
          _BackToCurrent(onTap: () => _backToCurrent(context)),
      ],
    );
  }

  /// Fixed-width chapter list for the wide layout. Same rows and same
  /// tap flow (confirmSwitch + listenTo) as the phone bottom sheet.
  Widget _chapterPane(BuildContext context, Book book) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 320,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Chapters (${book.chapters.length})',
              style: theme.textTheme.titleSmall,
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: book.chapters.length,
              itemBuilder: (c, i) {
                final status = chapterStatus(book, i, _reader);
                return ListTile(
                  leading: Text('${i + 1}'),
                  title: Text(book.chapters[i].title,
                      style: book.chapters[i].skippable
                          ? TextStyle(color: Theme.of(c).disabledColor)
                          : null),
                  subtitle: status == null ? null : Text(status),
                  selected: i == book.chapterIndex,
                  onTap: () async {
                    // Same flow as the bottom-sheet rows, minus the pop:
                    // the chapter playing carries on; others start at their
                    // bookmark, after asking if something is playing.
                    if (_reader.isCurrent(book, i)) return;
                    if (!await confirmSwitch(
                        context, book.chapters[i].title)) {
                      return;
                    }
                    await _reader.listenTo(book, i);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// The user scrolled away from the spoken sentence in the last few
  /// seconds: follow mode is paused until they come back.
  bool _recentlyScrolledAway() =>
      DateTime.now().difference(_userScrolledAt) < const Duration(seconds: 6);

  void _backToCurrent(BuildContext context) {
    final ch = _reader.chapter;
    if (ch == null || ch.utterances.isEmpty) return;
    final paragraph = ch.utterances[
        _reader.sentence.clamp(0, ch.utterances.length - 1)].paragraph;
    _scrolledToChapter = ch.index;
    _scrolledToParagraph = paragraph;
    _userScrolledAt = DateTime(2000);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _paragraphKeys[paragraph]?.currentContext;
      if (ctx != null && mounted) {
        // Reduced motion: jump instantly instead of animating the scroll.
        final instant = MediaQuery.disableAnimationsOf(context);
        Scrollable.ensureVisible(ctx,
            alignment: 0.35,
            duration: instant ? Duration.zero : AppMotion.medium);
      }
    });
  }

  void _onMenu(BuildContext context, String value, Book book) {
    switch (value) {
      case 'text':
        TextSettingsSheet.show(context);
      case 'voice':
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => const VoicesScreen(perBook: true)));
      case 'sleep':
        SleepSheet.show(context);
      case 'continuous':
        _reader.setContinuous(!book.continuous);
      case 'keys':
        showDialog<void>(
          context: context,
          builder: (c) => const AlertDialog(
            title: Text('Keyboard shortcuts'),
            content: Text('Space: play / pause\n'
                '← →: previous / next sentence\n'
                'Shift + ← →: previous / next chapter\n'
                '↑ ↓: playback speed\n'
                '+ −: text size'),
          ),
        );
      case 'report':
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => const PlaybackLogScreen()));
    }
  }

  Widget _chapterText(
      BuildContext context, LoadedChapter ch, Color textColor) {
    final services = AppServices.instance;
    final settings = services.settings;
    final theme = Theme.of(context);
    final typo = ReaderTypography.from(settings, services.fonts);
    // An imported face is registered once; until it is ready (or if it
    // fails) the default face is drawn, and the screen redraws on arrival.
    final fontId = customFontId(settings.readerFont);
    if (fontId.isNotEmpty) services.fonts.ensureLoaded(fontId);
    final size = typo.size;
    // Line spacing is a pure display multiplier on the style height, so it
    // never touches the cached audio.
    TextStyle spaced(TextStyle s) =>
        s.copyWith(height: (s.height ?? 1.55) * typo.lineSpacing);
    final base = reading(theme.textTheme.bodyLarge,
            family: typo.family, size: size)
        .copyWith(color: textColor);
    final heading =
        display(base, size: size + 6, height: 1.3).copyWith(color: textColor);
    // Headings keep the chosen face too, with the same glyph fallbacks.
    final headingStyle = typo.isCustom
        ? heading.copyWith(
            fontFamily: typo.family, fontFamilyFallback: readingFallback)
        : heading;
    final current = _reader.sentence;
    final horizontal = typo.marginDp;
    final content = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(horizontal, 20, horizontal, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (pi, para) in ch.paragraphs.indexed)
            Padding(
              key: _paragraphKeys.putIfAbsent(pi, GlobalKey.new),
              padding: EdgeInsets.only(bottom: typo.gapAfter(pi)),
              child: para.isSceneBreak
                  ? Center(
                      child: Text('✦  ✦  ✦',
                          style: TextStyle(
                              color: theme.colorScheme.primary,
                              letterSpacing: 4)))
                  : SentenceParagraph(
                      paragraph: para,
                      paragraphIndex: pi,
                      utteranceOf: (si) => ch.utteranceAt(pi, si),
                      currentUtterance: current,
                      base: spaced(_teluguAware(base, para)),
                      heading: spaced(_teluguAware(headingStyle, para)),
                      isHeading: pi == 0,
                      textAlign: typo.align,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _reader.jumpTo(ch.index, ch.paragraphStarts[pi]);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Jumping to that paragraph…'),
                            duration: Duration(seconds: 1),
                          ),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
    // On a wide window the column keeps a comfortable line length.
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: typo.maxWidth + 2 * horizontal),
        child: content,
      ),
    );
  }

  /// Telugu paragraphs get taller lines and a touch more size so mixed
  /// text never feels cramped.
  TextStyle _teluguAware(TextStyle style, Paragraph para) {
    if (teluguShare([for (final s in para.sentences) s]) < 0.2) return style;
    return style.copyWith(fontSize: (style.fontSize ?? 19) + 1, height: 1.8);
  }

  void _showChapters(BuildContext context) {
    final book = _reader.book!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (c, scroll) => ListView.builder(
          controller: scroll,
          itemCount: book.chapters.length,
          itemBuilder: (c, i) {
            final status = chapterStatus(book, i, _reader);
            return ListTile(
              leading: Text('${i + 1}'),
              title: Text(book.chapters[i].title,
                  style: book.chapters[i].skippable
                      ? TextStyle(color: Theme.of(c).disabledColor)
                      : null),
              subtitle: status == null ? null : Text(status),
              selected: i == book.chapterIndex,
              onTap: () async {
                Navigator.pop(c);
                // The chapter playing carries on; others start at their
                // bookmark, after asking if something is playing.
                if (_reader.isCurrent(book, i)) return;
                if (!await confirmSwitch(context, book.chapters[i].title)) return;
                await _reader.listenTo(book, i);
              },
            );
          },
        ),
      ),
    );
  }
}

/// Pill that appears after a manual scroll: follow mode is paused until
/// the listener comes back to the spoken sentence.
class _BackToCurrent extends StatelessWidget {
  final VoidCallback onTap;

  const _BackToCurrent({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: FilledButton.tonalIcon(
          onPressed: onTap,
          icon: const Icon(Icons.vertical_align_center),
          label: const Text('Back to current'),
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
    final share = teluguShare([
      for (final p in ch.paragraphs) ...p.sentences,
    ]);
    final String text;
    if (lang != 'te' && share > 0.2) {
      text = 'This chapter is in Telugu, which the current voice cannot read. '
          'Choose a Telugu voice.';
    } else if (lang == 'te' && share < 0.05) {
      text = 'This chapter is in English. A Telugu voice reads it poorly; '
          'choose an English voice.';
    } else {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Icon(Icons.translate, color: theme.colorScheme.onTertiaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                style: TextStyle(color: theme.colorScheme.onTertiaryContainer)),
          ),
          TextButton(
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const VoiceLabScreen())),
            child: const Text('Voices'),
          ),
        ]),
      ),
    );
  }
}

/// Transport sheet. Collapsible: the drag handle (or a swipe down)
/// collapses to a compact row (scrubber + play); tapping re-expands.
/// Manual scrolling auto-collapses the sheet after 5 s so the text gets
/// the screen. All in-reader state; the controller calls are unchanged.
class _Controls extends StatefulWidget {
  final ReaderController reader;
  final DateTime userScrolledAt;

  const _Controls({required this.reader, required this.userScrolledAt});

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  bool _collapsed = false;

  /// Set when the listener re-expands by hand: a pending auto-collapse
  /// from the same scroll session must not fire.
  bool _expandLocked = false;
  Timer? _collapseTimer;

  @override
  void didUpdateWidget(covariant _Controls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userScrolledAt != oldWidget.userScrolledAt) {
      _expandLocked = false;
      _collapseTimer?.cancel();
      _collapseTimer = Timer(const Duration(seconds: 5), () {
        if (mounted && !_expandLocked && !_collapsed) {
          setState(() => _collapsed = true);
        }
      });
    }
  }

  @override
  void dispose() {
    _collapseTimer?.cancel();
    super.dispose();
  }

  void _expand() {
    _collapseTimer?.cancel();
    setState(() {
      _collapsed = false;
      _expandLocked = true;
    });
  }

  void _toggle() {
    if (_collapsed) {
      _expand();
    } else {
      setState(() => _collapsed = true);
    }
  }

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
      elevation: 12,
      shadowColor: Colors.black54,
      color: theme.colorScheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _handle(theme, onTap: _collapsed ? _expand : _toggle),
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
                      onClose: () => AppServices.instance.settings
                          .update(seenSentenceHint: true)),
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
                _QuickActions(reader: widget.reader),
              ],
            ],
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
            child: Text('Tap ‹ › to skip a sentence',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant)),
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
        final playing = (state?.playing ?? false) &&
            state?.processingState != ProcessingState.completed;
        // 44 + 2x14 padding = the 72 dp hero target.
        return IconButton.filled(
          iconSize: 44,
          padding: const EdgeInsets.all(14),
          tooltip: playing ? 'Pause' : 'Play',
          icon: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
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
        Text('Sentence ${reader.sentence + 1} of $total · $eta',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Four identical tonal chips: speed (slider sheet), text settings, the
/// voice name, and save-this-place (filled bookmark when this chapter
/// already has a saved position).
class _QuickActions extends StatelessWidget {
  final ReaderController reader;

  const _QuickActions({required this.reader});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([s.settings, s.voice, reader]),
      builder: (context, _) {
        final book = reader.book;
        final current = reader.chapter?.index ?? book?.chapterIndex;
        final marked = book != null &&
            current != null &&
            book.marks.containsKey(current);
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
                label: const Text('Aa'),
                onPressed: () => TextSettingsSheet.show(context),
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar:
                    const Icon(Icons.record_voice_over_outlined, size: 18),
                label: Text(s.voice.voice.name),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const VoiceLabScreen())),
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: Icon(
                    marked ? Icons.bookmark : Icons.bookmark_border,
                    size: 18),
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
        const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.reader.sleepRemaining;
    return Text(widget.reader.sleepAtChapterEnd
        ? 'End of chapter'
        : left == null
            ? 'Sleep'
            : formatCountdown(left));
  }
}
