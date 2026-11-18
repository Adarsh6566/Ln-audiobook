import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../bench/voice_benchmark.dart';
import '../player/player_controls.dart';
import '../services/app_services.dart';
import 'voice_card.dart';

/// Reads a passage and shows how fast this phone generates speech; also the
/// place to try thread counts.
class VoiceLabScreen extends StatefulWidget {
  const VoiceLabScreen({super.key});

  @override
  State<VoiceLabScreen> createState() => _VoiceLabScreenState();
}

class _VoiceLabScreenState extends State<VoiceLabScreen> {
  final _s = AppServices.instance;
  final _text = TextEditingController(text: samplePassage);

  bool _running = false;
  bool _hasAudio = false;
  (int, int)? _progress;
  BenchmarkResult? _result;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
      _result = null;
      _progress = null;
    });
    try {
      // One player for the whole app: reading stops (position saved).
      await _s.reader.close();
      final engine = await _s.voice.engine();
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final voiceName = _s.voice.voice.name;
      var sentences = 0;
      final result = await runBenchmark(
        engine: engine,
        text: _text.text,
        output: File(p.join(dir.path, 'voice_lab_$stamp.wav')),
        numThreads: _s.voice.threads,
        onProgress: (done, total) {
          if (mounted) setState(() => _progress = (done, total));
        },
        // Start talking as soon as the first sentence exists; the rest is
        // appended while it plays.
        onSentence: (file) async {
          final source = AudioSource.file(file.path,
              tag: MediaItem(
                  id: 'voice-lab-$stamp-${sentences++}',
                  title: 'Voice Lab sample',
                  artist: voiceName,
                  album: 'Voice Lab'));
          if (sentences == 1) {
            await _s.player.setAudioSources([source]);
            _s.player.play();
            if (mounted) setState(() => _hasAudio = true);
          } else {
            final ranOut =
                _s.player.processingState == ProcessingState.completed;
            await _s.player.addAudioSource(source);
            if (ranOut) {
              await _s.player.seek(Duration.zero, index: sentences - 1);
              _s.player.play();
            }
          }
        },
      );
      setState(() => _result = result);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Voice Lab')),
      bottomNavigationBar:
          _hasAudio ? PlayerControls(player: _s.player) : null,
      body: ListenableBuilder(
        listenable: Listenable.merge([_s.voice, _s.settings]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            VoiceCard(voice: _s.voice, showWhenInstalled: true),
            if (_s.voice.installed) ...[
              const SizedBox(height: 12),
              Text('CPU threads (phone has ${Platform.numberOfProcessors} cores)'),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('1')),
                  ButtonSegment(value: 2, label: Text('2')),
                  ButtonSegment(value: 4, label: Text('4')),
                  ButtonSegment(value: 6, label: Text('6')),
                ],
                selected: {_s.voice.threads},
                onSelectionChanged: _running
                    ? null
                    : (v) async {
                        await _s.settings.update(threads: v.first);
                        _s.voice.setThreads(v.first);
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                maxLines: 10,
                minLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Text to read',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _running ? null : _run,
                icon: const Icon(Icons.record_voice_over),
                label: Text(_running
                    ? (_progress == null
                        ? 'Loading voice…'
                        : 'Generating sentence ${_progress!.$1} of ${_progress!.$2}…')
                    : 'Read it'),
              ),
            ],
            const SizedBox(height: 12),
            if (_error != null)
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_result != null) _resultCard(context, _result!),
          ],
        ),
      ),
    );
  }

  Widget _resultCard(BuildContext context, BenchmarkResult r) {
    final verdict = r.rtf < 0.8
        ? 'Fast enough to read live.'
        : r.rtf < 1.0
            ? 'Just fast enough to read live; generating ahead will help.'
            : 'Slower than real time — the app will prepare audio ahead, and '
                'may pause briefly to catch up.';
    String secs(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
    final load = _s.voice.lastLoadTime;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${(1 / r.rtf).toStringAsFixed(1)}× faster than real time',
                style: Theme.of(context).textTheme.headlineSmall),
            Text(verdict),
            const Divider(height: 24),
            _row('Audio length', '${r.totalAudioSeconds.toStringAsFixed(1)} s'),
            _row('Generation time', secs(r.totalGeneration)),
            _row('First sentence ready after', secs(r.firstSentenceLatency)),
            _row('Slowest sentence RTF', r.slowest.rtf.toStringAsFixed(2)),
            if (load != null) _row('Voice load time', secs(load)),
            _row('Threads', '${r.numThreads}'),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );
}
