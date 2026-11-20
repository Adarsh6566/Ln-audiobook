import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

/// Bottom player bar: seek bar, back/forward 10 s, and a large play/pause.
/// The same play/pause also appears in the notification and on the lock
/// screen (via just_audio_background), so these stay in sync automatically.
///
/// Lab-only widget: the player holds benchmark sentences here, never book
/// audio. Do NOT reuse it to drive book playback — that must go through
/// ReaderController.togglePlay/_restart, or book position and the producer
/// fall out of sync and the book never advances (issue #5).
class PlayerControls extends StatelessWidget {
  final AudioPlayer player;

  const PlayerControls({super.key, required this.player});

  static const _skip = Duration(seconds: 10);

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _seekBar(context),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    iconSize: 32,
                    tooltip: 'Back 10 seconds',
                    icon: const Icon(Icons.replay_10),
                    onPressed: () => _seekBy(-_skip),
                  ),
                  const SizedBox(width: 16),
                  _playPause(),
                  const SizedBox(width: 16),
                  IconButton(
                    iconSize: 32,
                    tooltip: 'Forward 10 seconds',
                    icon: const Icon(Icons.forward_10),
                    onPressed: () => _seekBy(_skip),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playPause() {
    return StreamBuilder<PlayerState>(
      stream: player.playerStateStream,
      builder: (context, snap) {
        final state = snap.data;
        final finished = state?.processingState == ProcessingState.completed;
        final playing = (state?.playing ?? false) && !finished;
        return IconButton.filled(
          iconSize: 40,
          tooltip: playing ? 'Pause' : 'Play',
          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          onPressed: () async {
            if (playing) {
              await player.pause();
            } else {
              // Restart the whole sample from the first sentence: a bare
              // seek(0) would resume the last sentence only.
              if (finished) await player.seek(Duration.zero, index: 0);
              player.play();
            }
          },
        );
      },
    );
  }

  Widget _seekBar(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, snap) {
        final total = player.duration ?? Duration.zero;
        final position = snap.data ?? Duration.zero;
        final max = total.inMilliseconds.toDouble();
        final value = position.inMilliseconds.clamp(0, total.inMilliseconds);
        final style = Theme.of(context).textTheme.bodySmall;
        return Row(
          children: [
            Text(_format(position), style: style),
            Expanded(
              child: Slider(
                max: max > 0 ? max : 1,
                value: max > 0 ? value.toDouble() : 0,
                onChanged: max > 0
                    ? (v) => player.seek(Duration(milliseconds: v.round()))
                    : null,
              ),
            ),
            Text(_format(total), style: style),
          ],
        );
      },
    );
  }

  Future<void> _seekBy(Duration delta) async {
    final total = player.duration;
    if (total == null) return;
    var target = player.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (target > total) target = total;
    await player.seek(target);
  }

  static String _format(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
