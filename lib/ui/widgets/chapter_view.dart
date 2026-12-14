/// The scrolling chapter text: paragraphs with the spoken sentence
/// highlighted, auto-scroll that follows narration, and a "Back to current"
/// pill once the reader has scrolled away.
///
/// Takes plain inputs (a listenable plus a getter for the spoken sentence)
/// instead of the ReaderController so it can be tested with a fake.
///
/// Scroll rules, all display-only:
/// - The spoken paragraph is kept on screen, but only scrolled when it nears
///   an edge ([paragraphComfortablyVisible]), not on every paragraph.
/// - After the reader drags the page, following pauses for [quiet] and the
///   pill appears if the spoken text is out of sight. Narration never snaps
///   the page back mid-read.
library;

import 'package:flutter/material.dart';

import '../../reader/utterances.dart';
import '../../text/sentences.dart';
import '../../text/telugu.dart';
import '../follow_policy.dart';
import '../reader_typography.dart';
import '../theme.dart';
import 'sentence_text.dart';

class ChapterView extends StatefulWidget {
  final LoadedChapter chapter;

  /// Fires whenever the spoken sentence may have changed.
  final Listenable listenable;
  final int Function() sentence;
  final ReaderTypography typography;
  final Color textColor;
  final void Function(int paragraph) onParagraphTap;

  /// Shown after the last paragraph (previous / next chapter buttons).
  final Widget? footer;
  final double? highlightStrength;

  /// How long after a manual scroll auto-follow stays off.
  final Duration quiet;
  final DateTime Function() now;

  const ChapterView({
    super.key,
    required this.chapter,
    required this.listenable,
    required this.sentence,
    required this.typography,
    required this.textColor,
    required this.onParagraphTap,
    this.footer,
    this.highlightStrength,
    this.quiet = const Duration(seconds: 6),
    this.now = DateTime.now,
  });

  @override
  State<ChapterView> createState() => ChapterViewState();
}

class ChapterViewState extends State<ChapterView> {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();
  final _viewKey = GlobalKey();
  int? _lastParagraph;
  DateTime? _userScrolledAt;
  bool _away = false;

  /// For tests: whether the pill is showing.
  bool get away => _away;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_onTick);
    // Opening mid-chapter: start at the spoken paragraph, without animating.
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(force: true));
  }

  @override
  void didUpdateWidget(covariant ChapterView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_onTick);
      widget.listenable.addListener(_onTick);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onTick);
    _scroll.dispose();
    super.dispose();
  }

  int? _spokenParagraph() {
    final ch = widget.chapter;
    if (ch.utterances.isEmpty) return null;
    final i = widget.sentence().clamp(0, ch.utterances.length - 1);
    return ch.utterances[i].paragraph;
  }

  bool get _recentlyScrolled =>
      _userScrolledAt != null &&
      widget.now().difference(_userScrolledAt!) < widget.quiet;

  void _onTick() {
    // Redraw the highlight even when nothing above this widget rebuilds.
    if (mounted) setState(() {});
    _follow();
  }

  void _follow({bool force = false, bool animate = true}) {
    final p = _spokenParagraph();
    if (p == null || !mounted) return;
    if (!force) {
      if (p == _lastParagraph) return;
      if (_recentlyScrolled) return;
    }
    _lastParagraph = p;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _keys[p]?.currentContext;
      if (ctx == null) return;
      if (!force && _isVisible(ctx)) {
        if (_away) setState(() => _away = false);
        return;
      }
      // Reduced motion: jump instead of animating.
      final instant = !animate || MediaQuery.disableAnimationsOf(ctx);
      Scrollable.ensureVisible(
        ctx,
        alignment: force ? 0.35 : 0.3,
        duration: instant ? Duration.zero : AppMotion.medium,
        curve: Curves.easeOut,
      );
      if (_away) setState(() => _away = false);
    });
    // A post-frame callback alone does not schedule a frame.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _isVisible(BuildContext paragraphContext) {
    final box = paragraphContext.findRenderObject();
    final view = _viewKey.currentContext?.findRenderObject();
    if (box is! RenderBox || view is! RenderBox || !box.attached) {
      return false;
    }
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    return paragraphComfortablyVisible(
      top: top,
      bottom: top + box.size.height,
      viewport: view.size.height,
    );
  }

  bool _currentVisible() {
    final p = _spokenParagraph();
    final ctx = p == null ? null : _keys[p]?.currentContext;
    return ctx != null && _isVisible(ctx);
  }

  bool _onScroll(UserScrollNotification n) {
    _userScrolledAt = widget.now();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final away = !_currentVisible();
      if (away != _away) setState(() => _away = away);
    });
    return false;
  }

  void backToCurrent() {
    _userScrolledAt = null;
    setState(() => _away = false);
    _follow(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final typo = widget.typography;
    final ch = widget.chapter;
    final current = widget.sentence();
    TextStyle spaced(TextStyle s) =>
        s.copyWith(height: (s.height ?? 1.55) * typo.lineSpacing);
    final base = reading(
      theme.textTheme.bodyLarge,
      family: typo.family,
      size: typo.size,
    ).copyWith(color: widget.textColor);
    final heading = display(
      base,
      size: typo.size + 6,
      height: 1.3,
    ).copyWith(color: widget.textColor);
    // An imported face drives headings too, with the same glyph fallbacks.
    final headingStyle = typo.isCustom
        ? heading.copyWith(
            fontFamily: typo.family,
            fontFamilyFallback: readingFallback,
          )
        : heading;
    final pad = typo.marginDp;
    final list = SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(pad, 20, pad, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (pi, para) in ch.paragraphs.indexed)
            Padding(
              key: _keys.putIfAbsent(pi, GlobalKey.new),
              padding: EdgeInsets.only(bottom: typo.gapAfter(pi)),
              child: para.isSceneBreak
                  ? Center(
                      child: Text(
                        '✦  ✦  ✦',
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          letterSpacing: 4,
                        ),
                      ),
                    )
                  : SentenceParagraph(
                      paragraph: para,
                      paragraphIndex: pi,
                      utteranceOf: (si) => ch.utteranceAt(pi, si),
                      currentUtterance: current,
                      base: spaced(_teluguAware(base, para)),
                      heading: spaced(_teluguAware(headingStyle, para)),
                      isHeading: pi == 0,
                      textAlign: typo.align,
                      highlightStrength: widget.highlightStrength,
                      onTap: () => widget.onParagraphTap(pi),
                    ),
            ),
          if (widget.footer != null) widget.footer!,
        ],
      ),
    );
    return Stack(
      children: [
        // The column keeps a comfortable line length on a wide window.
        Positioned.fill(
          key: _viewKey,
          child: NotificationListener<UserScrollNotification>(
            onNotification: _onScroll,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: typo.maxWidth + 2 * pad),
                child: list,
              ),
            ),
          ),
        ),
        if (_away)
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: Center(
              child: FilledButton.tonalIcon(
                onPressed: backToCurrent,
                icon: const Icon(Icons.vertical_align_center),
                label: const Text('Back to current'),
              ),
            ),
          ),
      ],
    );
  }

  /// Telugu paragraphs get taller lines and a touch more size so mixed
  /// text never feels cramped.
  TextStyle _teluguAware(TextStyle style, Paragraph para) {
    if (teluguShare([for (final s in para.sentences) s]) < 0.2) return style;
    return style.copyWith(fontSize: (style.fontSize ?? 19) + 1, height: 1.8);
  }
}
