/// Reader status in two small pieces, never a full-width band: a 2 dp
/// progress hairline under the app bar while the engine prepares or fetches,
/// and a single tappable line above the scrubber. Ready means nothing at
/// all. Tapping the line opens the detail sheet (message + Retry).
library;

import 'package:flutter/material.dart';

import '../../reader/reader_controller.dart';
import '../../services/app_services.dart';
import '../playback_log_screen.dart';
import '../theme.dart';

/// What the compact UI shows. `ready` renders nothing; `preparing` and
/// `fetching` also raise the hairline under the app bar.
enum _Kind { ready, preparing, fetching, offline, error, done }

_Kind _kindOf(ReaderController reader) {
  final msg = reader.message;
  // While a chapter loads, message is 'Loading “…”…' or 'Fetching the next
  // chapter…': that is fetching, not an offline failure.
  final fetching = msg != null &&
      (msg.startsWith('Fetching') || msg.startsWith('Loading'));
  switch (reader.status) {
    case ReaderStatus.idle:
      return _Kind.ready;
    case ReaderStatus.preparing:
    case ReaderStatus.waiting:
      if (fetching) return _Kind.fetching;
      return _Kind.preparing;
    case ReaderStatus.error:
      return _Kind.error;
    case ReaderStatus.finished:
      return _Kind.done;
    case ReaderStatus.reading:
      if (fetching) return _Kind.fetching;
      if (msg != null) return _Kind.offline;
      if (reader.bufferedMinutes < 1) return _Kind.preparing;
      return _Kind.ready;
  }
}

/// Single tappable status line shown above the scrubber. Renders nothing
/// when the reader is ready (buffered audio, no message).
class StatusStrip extends StatelessWidget {
  const StatusStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final reader = AppServices.instance.reader;
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) {
        final kind = _kindOf(reader);
        if (kind == _Kind.ready) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return InkWell(
          onTap: () => _showDetail(context, reader),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _leading(theme, kind, reader, context),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(_text(reader, kind),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: kind == _Kind.error
                              ? theme.colorScheme.error
                              : null)),
                ),
                if (kind == _Kind.error)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text('Details',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _text(ReaderController reader, _Kind kind) {
    switch (kind) {
      case _Kind.ready:
        return '';
      case _Kind.preparing:
        // Leftover buffer while the engine works in the background: the
        // listener can keep going, so say how much is ready.
        if (reader.bufferedMinutes >= 1) {
          return '${reader.bufferedMinutes.toStringAsFixed(0)} min ready';
        }
        return 'Preparing next sentences…';
      case _Kind.fetching:
        return 'Fetching next chapter…';
      case _Kind.offline:
        return "Offline: using what's prepared";
      case _Kind.error:
        return reader.message ?? 'Something went wrong.';
      case _Kind.done:
        return reader.message ?? 'Finished.';
    }
  }

  Widget _leading(
      ThemeData theme, _Kind kind, ReaderController reader, BuildContext context) {
    final scheme = theme.colorScheme;
    final extra = theme.extension<AppColors>()!;
    switch (kind) {
      case _Kind.ready:
        return Container(
            width: 8,
            height: 8,
            decoration:
                BoxDecoration(color: scheme.tertiary, shape: BoxShape.circle));
      case _Kind.preparing:
        // Amber pulse (static dot when animations are reduced).
        if (reader.bufferedMinutes >= 1) {
          return Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                  color: scheme.tertiary, shape: BoxShape.circle));
        }
        return _PulseDot(color: scheme.secondary);
      case _Kind.fetching:
        return const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2));
      case _Kind.offline:
        return Container(
            width: 8,
            height: 8,
            decoration:
                BoxDecoration(color: extra.textMuted, shape: BoxShape.circle));
      case _Kind.error:
        return Container(
            width: 8,
            height: 8,
            decoration:
                BoxDecoration(color: scheme.error, shape: BoxShape.circle));
      case _Kind.done:
        return Container(
            width: 8,
            height: 8,
            decoration:
                BoxDecoration(color: extra.textMuted, shape: BoxShape.circle));
    }
  }

  void _showDetail(BuildContext context, ReaderController reader) {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Reading status', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(reader.message ?? 'Everything is running normally.'),
              const SizedBox(height: 16),
              Row(
                children: [
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(c);
                      reader.togglePlay();
                    },
                    child: const Text('Retry'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(c);
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const PlaybackLogScreen()));
                    },
                    child: const Text('Playback log'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thin indeterminate hairline pinned directly under the app bar while the
/// engine prepares or fetches. Nothing at all otherwise.
class ReaderProgressBar extends StatelessWidget {
  const ReaderProgressBar({super.key});

  @override
  Widget build(BuildContext context) {
    final reader = AppServices.instance.reader;
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) {
        final kind = _kindOf(reader);
        if (kind != _Kind.preparing && kind != _Kind.fetching) {
          return const SizedBox.shrink();
        }
        final theme = Theme.of(context);
        return ProgressIndicatorTheme(
          data: theme.progressIndicatorTheme.copyWith(linearMinHeight: 2),
          child: const SizedBox(
            height: 2,
            child: LinearProgressIndicator(),
          ),
        );
      },
    );
  }
}

/// Small dot that breathes while the engine prepares. Static when the
/// system asks for reduced motion.
class _PulseDot extends StatefulWidget {
  final Color color;

  const _PulseDot({required this.color});

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Container(
          width: 8,
          height: 8,
          decoration:
              BoxDecoration(color: widget.color, shape: BoxShape.circle));
    }
    return FadeTransition(
      opacity: _pulse.drive(CurveTween(curve: Curves.easeInOut)),
      child: Container(
          width: 8,
          height: 8,
          decoration:
              BoxDecoration(color: widget.color, shape: BoxShape.circle)),
    );
  }
}
