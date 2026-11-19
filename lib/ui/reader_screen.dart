import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../library/library.dart';
import '../reader/reader_controller.dart';
import '../reader/utterances.dart';
import '../services/app_services.dart';
import '../text/sentences.dart';
import '../text/telugu.dart';
import 'chapter_status.dart';
import 'playback_log_screen.dart';
import 'theme.dart';
import 'voice_lab_screen.dart';
import 'widgets/sentence_text.dart';
import 'widgets/speed_sheet.dart';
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
        Scrollable.ensureVisible(ctx,
            alignment: 0.3, duration: const Duration(milliseconds: 300));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The text size changes from the menu: redraw the chapter when it does.
    return ListenableBuilder(
      listenable: AppServices.instance.settings,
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
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _reader.skipSentence(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _reader.skipSentence(1),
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

  void _stepSpeed(int direction) {
    final s = AppServices.instance;
    final now = s.settings.speed;
    var next = readerSpeeds.first;
    for (final speed in readerSpeeds) {
      if (direction > 0 && speed > now) {
        next = speed;
        break;
      }
      if (direction < 0 && speed < now) next = speed;
    }
    s.player.setSpeed(next);
    s.settings.update(speed: next);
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
                        enabled: false,
                        child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.bedtime_outlined),
                            title: Text('Sleep timer (coming soon)')),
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
            bottomNavigationBar: _Controls(reader: _reader),
          ),
        );
      },
    );
  }

  /// The reading column: status, voice hint, chapter text, back-to-current
  /// pill. Shared unchanged by the phone and wide layouts.
  Widget _readingColumn(
      BuildContext context, LoadedChapter? ch, Color textColor) {
    return Column(
      children: [
        const StatusStrip(),
        _VoiceHint(reader: _reader),
        Expanded(
          child: ch == null
              ? const Center(child: CircularProgressIndicator())
              : NotificationListener<UserScrollNotification>(
                  onNotification: (_) {
                    _userScrolledAt = DateTime.now();
                    return false;
                  },
                  child: _chapterText(context, ch, textColor),
                ),
        ),
        if (ch != null && _recentlyScrolledAway())
          _BackToCurrent(onTap: _backToCurrent),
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

  void _backToCurrent() {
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
        Scrollable.ensureVisible(ctx,
            alignment: 0.35, duration: AppMotion.medium);
      }
    });
  }

  void _onMenu(BuildContext context, String value, Book book) {
    switch (value) {
      case 'text':
        TextSettingsSheet.show(context);
      case 'voice':
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => const VoiceLabScreen()));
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
    final settings = AppServices.instance.settings;
    final theme = Theme.of(context);
    final size = settings.textSize;
    final family = readerFamilyFor(settings.readerFont);
    final base = reading(theme.textTheme.bodyLarge, family: family, size: size)
        .copyWith(color: textColor);
    final heading =
        display(base, size: size + 6, height: 1.3).copyWith(color: textColor);
    final current = _reader.sentence;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (pi, para) in ch.paragraphs.indexed)
            Padding(
              key: _paragraphKeys.putIfAbsent(pi, GlobalKey.new),
              padding: EdgeInsets.only(bottom: pi == 0 ? 22 : 16),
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
                      base: _teluguAware(base, para),
                      heading: _teluguAware(heading, para),
                      isHeading: pi == 0,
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

class _Controls extends StatelessWidget {
  final ReaderController reader;

  const _Controls({required this.reader});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return Material(
      elevation: 12,
      shadowColor: Colors.black54,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Scrubber(reader: reader),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Previous chapter',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      reader.previousChapter();
                    },
                  ),
                  IconButton(
                    tooltip: 'Previous sentence',
                    iconSize: 30,
                    icon: const Icon(Icons.fast_rewind),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      reader.skipSentence(-1);
                    },
                  ),
                  StreamBuilder<PlayerState>(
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
                        icon: Icon(playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          reader.togglePlay();
                        },
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Next sentence',
                    iconSize: 30,
                    icon: const Icon(Icons.fast_forward),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      reader.skipSentence(1);
                    },
                  ),
                  IconButton(
                    tooltip: 'Next chapter',
                    icon: const Icon(Icons.skip_next),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      reader.nextChapter();
                    },
                  ),
                ],
              ),
              _QuickActions(reader: reader),
            ],
          ),
        ),
      ),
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
        Text('${reader.sentence + 1} / $total',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Speed chip (slider sheet), text size, voice, save-this-place.
class _QuickActions extends StatelessWidget {
  final ReaderController reader;

  const _QuickActions({required this.reader});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([s.settings, s.voice]),
      builder: (context, _) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              avatar: const Icon(Icons.speed, size: 18),
              label: Text('${s.settings.speed}×'),
              onPressed: () => SpeedSheet.show(context),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Text settings',
              icon: const Icon(Icons.text_fields),
              onPressed: () => TextSettingsSheet.show(context),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.record_voice_over_outlined, size: 18),
              label: Text(s.voice.voice.name),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const VoiceLabScreen())),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Save this place',
              icon: const Icon(Icons.bookmark_add_outlined),
              onPressed: () async {
                await reader.savePosition();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Place saved.'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
