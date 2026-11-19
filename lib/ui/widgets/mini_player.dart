/// Thin honest status strip for the reader: what the engine is doing,
/// never raw errors. Tapping opens the detail sheet (message + Retry).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../reader/reader_controller.dart';
import '../../services/app_services.dart';
import '../reader_screen.dart';
import '../theme.dart';

/// 64 dp persistent player: cover, title + chapter, play/pause, thin
/// chapter-progress line on top. Swipe down pauses and hides it until the
/// next book opens.
class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key});

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    final reader = AppServices.instance.reader;
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) {
        final book = reader.book;
        final ch = reader.chapter;
        if (book == null || reader.status == ReaderStatus.idle || _dismissed) {
          return const SizedBox.shrink();
        }
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final total = ch?.utterances.length ?? 0;
        final progress =
            total == 0 ? 0.0 : ((reader.sentence + 1) / total).clamp(0.0, 1.0);
        return Dismissible(
          key: ValueKey('mini-${book.id}'),
          direction: DismissDirection.down,
          onDismissed: (_) {
            _dismissed = true;
            if (reader.isRunning) reader.togglePlay();
          },
          child: Material(
            color: scheme.surfaceContainerHigh,
            child: InkWell(
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ReaderScreen())),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 64,
                  child: Column(
                    children: [
                      LinearProgressIndicator(
                          minHeight: 2, value: progress),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              _MiniCover(
                                  title: book.title,
                                  file: AppServices.instance.library
                                      .coverFile(book)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(book.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall),
                                    if (ch != null)
                                      Text(ch.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                  color: scheme.onSurfaceVariant)),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: reader.isRunning ? 'Pause' : 'Play',
                                icon: Icon(reader.isRunning
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  reader.togglePlay();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tiny tile: the saved cover when there is one, else a gradient initial.
class _MiniCover extends StatelessWidget {
  final String title;
  final File? file;

  const _MiniCover({required this.title, required this.file});

  @override
  Widget build(BuildContext context) {
    if (file != null) {
      return Container(
        width: 40,
        height: 48,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6)),
        clipBehavior: Clip.antiAlias,
        child: Image.file(
          file!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(context),
        ),
      );
    }
    return _fallback(context);
  }

  Widget _fallback(BuildContext context) {
    final seed = title.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff);
    final hue = (seed % 360).toDouble();
    return Container(
      width: 40,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSVColor.fromAHSV(1, hue, 0.45, 0.35).toColor(),
            HSVColor.fromAHSV(1, hue, 0.6, 0.55).toColor(),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        title.characters.isEmpty ? '♪' : title.characters.first,
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(color: Colors.white),
      ),
    );
  }
}
