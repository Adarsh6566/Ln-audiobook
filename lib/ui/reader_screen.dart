import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../reader/reader_controller.dart';
import '../reader/utterances.dart';
import '../services/app_services.dart';
import '../text/telugu.dart';
import 'chapter_status.dart';
import 'settings_screen.dart';
import 'theme.dart';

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
    // With a keyboard (on a laptop): Space plays or pauses, ← and → step back
    // or forward a sentence.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _reader.togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _reader.skipSentence(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _reader.skipSentence(1),
      },
      child: Focus(autofocus: true, child: _screen()),
    );
  }

  Widget _screen() {
    return ListenableBuilder(
      listenable: _reader,
      builder: (context, _) {
        final book = _reader.book;
        final ch = _reader.chapter;
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(book?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                if (ch != null)
                  Text(ch.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Chapters',
                icon: const Icon(Icons.list),
                onPressed: book == null ? null : () => _showChapters(context),
              ),
              if (book != null)
                PopupMenuButton<String>(
                  onSelected: (v) {
                    final settings = AppServices.instance.settings;
                    if (v == 'continuous') _reader.setContinuous(!book.continuous);
                    if (v == 'smaller') settings.update(textSize: settings.textSize - 2);
                    if (v == 'larger') settings.update(textSize: settings.textSize + 2);
                  },
                  itemBuilder: (_) => [
                    CheckedPopupMenuItem(
                      value: 'continuous',
                      checked: book.continuous,
                      child: const Text('Continue to next chapter'),
                    ),
                    const PopupMenuItem(
                      value: 'smaller',
                      child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.text_decrease),
                          title: Text('Smaller text')),
                    ),
                    const PopupMenuItem(
                      value: 'larger',
                      child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.text_increase),
                          title: Text('Larger text')),
                    ),
                  ],
                ),
            ],
          ),
          body: Column(
            children: [
              _StatusBanner(reader: _reader),
              _VoiceHint(reader: _reader),
              Expanded(
                child: ch == null
                    ? const Center(child: CircularProgressIndicator())
                    : NotificationListener<UserScrollNotification>(
                        onNotification: (_) {
                          _userScrolledAt = DateTime.now();
                          return false;
                        },
                        child: _chapterText(context, ch),
                      ),
              ),
            ],
          ),
          bottomNavigationBar: _Controls(reader: _reader),
        );
      },
    );
  }

  Widget _chapterText(BuildContext context, LoadedChapter ch) {
    final theme = Theme.of(context);
    final current = _reader.sentence;
    final size = AppServices.instance.settings.textSize;
    final base = serif(theme.textTheme.bodyLarge, size: size, height: 1.7)
        .copyWith(color: theme.colorScheme.onSurface);
    final heading =
        serif(base, weight: FontWeight.w700, size: size + 6, height: 1.3);
    final highlight = TextStyle(
      backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.2),
    );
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
                  : InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _reader.jumpTo(ch.index, ch.paragraphStarts[pi]),
                      child: Text.rich(
                        TextSpan(style: pi == 0 ? heading : base, children: [
                          for (final (si, sentence) in para.sentences.indexed)
                            TextSpan(
                              text: '$sentence ',
                              style: ch.utteranceAt(pi, si) == current
                                  ? highlight
                                  : null,
                            ),
                        ]),
                      ),
                    ),
            ),
        ],
      ),
    );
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
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
            child: const Text('Voices'),
          ),
        ]),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final ReaderController reader;

  const _StatusBanner({required this.reader});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (text, error, busy) = switch (reader.status) {
      ReaderStatus.preparing => (reader.message ?? 'Preparing the voice…', false, true),
      ReaderStatus.waiting => ('Generating the next sentences… (your phone is '
          'reading faster than it can speak)', false, true),
      ReaderStatus.error => (reader.message ?? 'Something went wrong.', true, false),
      ReaderStatus.finished => (reader.message ?? 'Finished.', false, false),
      _ => (reader.message, false, reader.message != null),
    };
    if (text == null) return const SizedBox.shrink();
    return Material(
      color: error
          ? theme.colorScheme.errorContainer
          : theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (busy) ...[
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 12),
            ],
            Expanded(child: Text(text)),
            if (error)
              TextButton(onPressed: reader.togglePlay, child: const Text('Retry')),
          ],
        ),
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
    final ch = reader.chapter;
    final total = ch?.utterances.length ?? 0;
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
              Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                        minHeight: 4,
                        value: total == 0 ? 0 : (reader.sentence + 1) / total),
                  ),
                  const SizedBox(width: 12),
                  Text(total == 0 ? '' : '${reader.sentence + 1} / $total',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Previous chapter',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: reader.previousChapter,
                  ),
                  IconButton(
                    tooltip: 'Previous sentence',
                    iconSize: 30,
                    icon: const Icon(Icons.fast_rewind),
                    onPressed: () => reader.skipSentence(-1),
                  ),
                  StreamBuilder<PlayerState>(
                    stream: s.player.playerStateStream,
                    builder: (context, snap) {
                      final state = snap.data;
                      final playing = (state?.playing ?? false) &&
                          state?.processingState != ProcessingState.completed;
                      return IconButton.filled(
                        iconSize: 40,
                        padding: const EdgeInsets.all(14),
                        tooltip: playing ? 'Pause' : 'Play',
                        icon: Icon(playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded),
                        onPressed: reader.togglePlay,
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Next sentence',
                    iconSize: 30,
                    icon: const Icon(Icons.fast_forward),
                    onPressed: () => reader.skipSentence(1),
                  ),
                  IconButton(
                    tooltip: 'Next chapter',
                    icon: const Icon(Icons.skip_next),
                    onPressed: reader.nextChapter,
                  ),
                ],
              ),
              _SpeedPicker(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedPicker extends StatelessWidget {
  static const _speeds = [0.8, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0];

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return ListenableBuilder(
      listenable: s.settings,
      builder: (context, _) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final speed in _speeds)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  label: Text('$speed×'),
                  selected: s.settings.speed == speed,
                  onSelected: (_) {
                    s.player.setSpeed(speed);
                    s.settings.update(speed: speed);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
