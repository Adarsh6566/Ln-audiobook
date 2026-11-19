/// Thin honest status strip for the reader: what the engine is doing,
/// never raw errors. Tapping opens the detail sheet (message + Retry).
library;

import 'package:flutter/material.dart';

import '../../reader/reader_controller.dart';
import '../../services/app_services.dart';
import '../playback_log_screen.dart';
import '../theme.dart';

class StatusStrip extends StatelessWidget {
  const StatusStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final reader = AppServices.instance.reader;
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) {
        final info = _info(reader);
        if (info == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Material(
          color: info.color(theme),
          child: InkWell(
            onTap: () => _showDetail(context, reader),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              child: Row(
                children: [
                  if (info.busy)
                    const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                            color: info.dot(theme), shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(info.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall),
                  ),
                  if (info.isError)
                    Text('Details',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  _StripInfo? _info(ReaderController reader) {
    switch (reader.status) {
      case ReaderStatus.preparing:
        return _StripInfo(reader.message ?? 'Preparing the voice…',
            busy: true, kind: _Kind.busy);
      case ReaderStatus.waiting:
        return const _StripInfo(
            'Catching up — generating the next sentences…',
            busy: true,
            kind: _Kind.busy);
      case ReaderStatus.error:
        return _StripInfo(reader.message ?? 'Something went wrong.',
            kind: _Kind.error);
      case ReaderStatus.finished:
        return _StripInfo(reader.message ?? 'Finished.', kind: _Kind.muted);
      case ReaderStatus.reading:
        // Queued audio keeps playing while the next chapter fails: say so
        // plainly instead of flashing the raw error.
        if (reader.message != null) {
          return const _StripInfo("Offline: playing what's prepared",
              kind: _Kind.muted);
        }
        final buffered = reader.bufferedMinutes;
        if (buffered < 1) {
          return const _StripInfo('Preparing next sentences…',
              busy: true, kind: _Kind.busy);
        }
        return _StripInfo(
            'Ready · ${buffered.toStringAsFixed(1)} min buffered',
            kind: _Kind.ready);
      case ReaderStatus.idle:
        return null;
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

enum _Kind { ready, busy, muted, error }

class _StripInfo {
  final String text;
  final bool busy;
  final _Kind kind;

  const _StripInfo(this.text, {this.busy = false, required _Kind kind})
      : kind = kind;

  bool get isError => kind == _Kind.error;

  Color color(ThemeData theme) {
    final scheme = theme.colorScheme;
    return switch (kind) {
      _Kind.ready => scheme.tertiaryContainer,
      _Kind.busy => scheme.secondaryContainer,
      _Kind.muted => scheme.surfaceContainerLow,
      _Kind.error => scheme.errorContainer,
    };
  }

  Color dot(ThemeData theme) {
    final scheme = theme.colorScheme;
    final extra = theme.extension<AppColors>()!;
    return switch (kind) {
      _Kind.ready => scheme.tertiary,
      _Kind.busy => scheme.secondary,
      _Kind.muted => extra.textMuted,
      _Kind.error => scheme.error,
    };
  }
}
