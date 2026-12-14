/// Voice cloning: make a narrator from the user's own recording, entirely on
/// this device. Explains what is needed first (and asks for consent), checks
/// the recording, then keeps profiles the user can try, use, rename and
/// delete. Profiles appear in the normal voice list under "Pocket".
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../audio/wav.dart';
import '../services/app_services.dart';
import '../services/clone_service.dart';
import '../services/voice_service.dart';
import '../tts/clone_profiles.dart';
import '../tts/voice_catalog.dart';
import '../tts/voice_pack.dart';

/// A file chosen by the user.
class PickedClip {
  final String name;
  final Uint8List bytes;

  const PickedClip(this.name, this.bytes);
}

Future<PickedClip?> pickClipFromDevice() async {
  final picked = await FilePicker.pickFile(
      type: FileType.custom, allowedExtensions: const ['wav', 'mp3']);
  if (picked == null) return null;
  return PickedClip(picked.name, await picked.readAsBytes());
}

/// Plays [file] on the app's one player (reading stops: position is saved).
Future<void> playOnAppPlayer(File file, String title) async {
  final s = AppServices.instance;
  await s.reader.close();
  await s.player.setAudioSource(AudioSource.file(file.path,
      tag: MediaItem(
          id: 'clone-${file.path.hashCode}-${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          album: 'Voice cloning')));
  s.player.play();
}

const previewSentence = 'The rain had not stopped for three days, and the '
    'old house stood quiet at the end of the lane.';

class VoiceCloningScreen extends StatefulWidget {
  final CloneService clones;
  final VoiceService voices;

  /// Seams for tests; the defaults use the device's picker and player.
  final Future<PickedClip?> Function() pick;
  final Future<ClipInspection> Function(Uint8List) inspect;
  final Future<void> Function(File, String) play;

  /// Selects a cloned voice as the app-wide narrator.
  final Future<void> Function(Voice)? useVoice;

  VoiceCloningScreen({
    super.key,
    CloneService? clones,
    VoiceService? voices,
    Future<PickedClip?> Function()? pick,
    Future<ClipInspection> Function(Uint8List)? inspect,
    Future<void> Function(File, String)? play,
    this.useVoice,
  })  : clones = clones ?? AppServices.instance.clones,
        voices = voices ?? AppServices.instance.voice,
        pick = pick ?? pickClipFromDevice,
        inspect = inspect ?? inspectBytesAsync,
        play = play ?? playOnAppPlayer;

  @override
  State<VoiceCloningScreen> createState() => _VoiceCloningScreenState();
}

class _VoiceCloningScreenState extends State<VoiceCloningScreen> {
  String? _busy;

  CloneService get _clones => widget.clones;
  VoiceService get _voices => widget.voices;

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _create() async {
    final agreed = await showDialog<bool>(
        context: context, builder: (_) => const _ExplainerDialog());
    if (agreed != true || !mounted) return;
    final clip = await widget.pick();
    if (clip == null || !mounted) return;
    setState(() => _busy = 'Checking the recording…');
    ClipInspection result;
    try {
      result = await widget.inspect(clip.bytes);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
    if (!mounted) return;
    if (result.blocked) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text("This recording can't be used"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final b in result.blockers) Text('• $b')],
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(c), child: const Text('OK')),
          ],
        ),
      );
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'Name this voice',
        initial: _guessName(clip.name),
        okLabel: 'Create voice',
        intro:
            'Ready: ${result.prepared!.seconds.toStringAsFixed(1)} seconds of '
            'speech after trimming.',
        notes: result.warnings,
        validate: (n) => _clones.store.checkName(n, _clones.profiles),
      ),
    );
    if (name == null || !mounted) return;
    try {
      final profile = await _clones.create(name, result.prepared!);
      _snack('"${profile.name}" created. '
          '${_voices.cloneModelInstalled ? '' : 'Download the cloning model to hear it.'}');
    } on CloneProfileError catch (e) {
      _snack('$e');
    }
  }

  static String _guessName(String file) {
    final base = p.basenameWithoutExtension(file).replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return base.isEmpty ? 'My voice' : (base.length > 40 ? base.substring(0, 40) : base);
  }

  Future<void> _rename(CloneProfile profile) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'Rename voice',
        initial: profile.name,
        okLabel: 'Rename',
        validate: (n) => _clones.store
            .checkName(n, _clones.profiles, exceptId: profile.id),
      ),
    );
    if (name == null) return;
    try {
      await _clones.rename(profile, name);
    } on CloneProfileError catch (e) {
      _snack('$e');
    }
  }

  Future<void> _delete(CloneProfile profile) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${profile.name}?'),
        content: const Text('The voice and its saved recording are removed '
            'from this device.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await _clones.delete(profile);
  }

  Future<void> _hearSample(CloneProfile profile) async {
    try {
      await widget.play(_clones.sampleFile(profile), '${profile.name} (recording)');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _tryVoice(CloneProfile profile) async {
    final voice = _clones.voiceOf(profile);
    if (voice == null) return;
    setState(() => _busy = 'Making a sample in ${profile.name}…');
    try {
      final r = await _voices.synthesizePreview(voice, previewSentence);
      if (r.samples.isEmpty) {
        throw StateError('The model returned no audio.');
      }
      final dir = await getTemporaryDirectory();
      final out = File(p.join(dir.path, 'clone_preview.wav'));
      await writeWav(out, r.samples, r.sampleRate);
      if (mounted) setState(() => _busy = null);
      await widget.play(out, '${profile.name} (preview)');
    } catch (e) {
      _snack('Could not make a preview: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _use(CloneProfile profile) async {
    final v = _clones.voiceOf(profile);
    if (v == null) return;
    if (widget.useVoice != null) {
      await widget.useVoice!(v);
    } else {
      final s = AppServices.instance;
      await s.reader.close();
      await s.library.deleteAudio();
      await s.voice.select(v);
      s.voice.prewarm();
    }
    _snack('${profile.name} is now your narrator.');
  }

  Future<void> _deleteModel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete the cloning model?'),
        content: const Text('Your voices and recordings are kept, but they '
            'cannot speak until the model is downloaded again (198 MB).'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await _voices.removeCloneModel();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Voice cloning')),
      body: ListenableBuilder(
        listenable: Listenable.merge([_clones, _voices]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const Text('Make a narrator that sounds like you, from a short '
                'recording. Everything happens on this device: the recording '
                'is never uploaded.'),
            const SizedBox(height: 12),
            _modelCard(theme),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('create-voice'),
              onPressed: _busy == null ? _create : null,
              icon: const Icon(Icons.mic_none_rounded),
              label: const Text('Create a voice from a recording'),
            ),
            if (_busy != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(children: [
                  const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_busy!)),
                ]),
              ),
            const SizedBox(height: 16),
            Text('Your voices', style: theme.textTheme.titleMedium),
            if (_clones.profiles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('None yet.',
                    style: TextStyle(color: theme.colorScheme.outline)),
              ),
            for (final profile in _clones.profiles) _profileCard(theme, profile),
            const SizedBox(height: 16),
            Text('What to expect', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const _Limits(),
          ],
        ),
      ),
    );
  }

  Widget _modelCard(ThemeData theme) {
    final installing = _voices.installing[pocketPack.id];
    final failed = _voices.failedPackId == pocketPack.id;
    Widget trailing;
    String status;
    if (installing != null) {
      status = 'Downloading ${(installing * 100).round()}% of '
          '${pocketPack.sizeMb} MB';
      trailing = IconButton(
          tooltip: 'Cancel download',
          icon: const Icon(Icons.close),
          onPressed: () => _voices.cancelInstall(pocketPack));
    } else if (_voices.cloneModelInstalled) {
      status = 'Downloaded. Used by every cloned voice.';
      trailing = PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (_) => _deleteModel(),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'delete', child: Text('Delete the model')),
        ],
      );
    } else {
      status = failed
          ? 'Download failed. ${_voices.error ?? ''}'
          : '${pocketPack.sizeMb} MB, downloaded once. You can create voices '
              'first, but they need it to speak.';
      trailing = FilledButton.tonal(
          key: const ValueKey('download-model'),
          onPressed: _voices.installCloneModel,
          child: Text(failed ? 'Retry' : 'Download'));
    }
    return Card(
      child: ListTile(
        leading: const Icon(Icons.memory_outlined),
        title: const Text('Cloning model (Pocket TTS)'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(status),
            if (installing != null) ...[
              const SizedBox(height: 4),
              LinearProgressIndicator(value: installing),
            ],
          ],
        ),
        trailing: trailing,
      ),
    );
  }

  Widget _profileCard(ThemeData theme, CloneProfile profile) {
    final active = _voices.voice.id == profile.voiceId;
    final ready = profile.usable && _voices.cloneModelInstalled;
    return Card(
      key: ValueKey('profile-${profile.id}'),
      child: ListTile(
        leading: CircleAvatar(
            child: Icon(profile.usable
                ? Icons.record_voice_over_rounded
                : Icons.error_outline)),
        title: Text(profile.name),
        subtitle: Text(profile.usable
            ? '${profile.seconds.round()} s recording${active ? ' · Active' : ''}'
            : 'Damaged: ${profile.damage} Delete it and create it again.'),
        trailing: PopupMenuButton<String>(
          tooltip: 'Voice actions',
          onSelected: (a) => switch (a) {
            'sample' => _hearSample(profile),
            'try' => _tryVoice(profile),
            'use' => _use(profile),
            'rename' => _rename(profile),
            _ => _delete(profile),
          },
          itemBuilder: (_) => [
            if (profile.usable)
              const PopupMenuItem(value: 'sample', child: Text('Hear my recording')),
            if (ready)
              const PopupMenuItem(value: 'try', child: Text('Try this voice')),
            if (ready && !active)
              const PopupMenuItem(value: 'use', child: Text('Use as narrator')),
            if (profile.usable)
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }
}

/// What the person must know and agree to before importing.
class _ExplainerDialog extends StatefulWidget {
  const _ExplainerDialog();

  @override
  State<_ExplainerDialog> createState() => _ExplainerDialogState();
}

class _ExplainerDialogState extends State<_ExplainerDialog> {
  bool _agreed = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Before you import'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('A good recording:'),
            const SizedBox(height: 4),
            const Text('• One person speaking, 10 to 20 seconds of natural '
                'reading (at least 3 seconds of speech; 8 or more is better).'),
            const Text('• A quiet room, no music or other voices, and not '
                'too loud or distorted.'),
            const Text('• A WAV or MP3 file (MP3 at 32, 44.1 or 48 kHz, which '
                'is what nearly all recorders and phones make). M4A, AAC and '
                'other formats are not supported yet; export those as MP3 or '
                'WAV first.'),
            const SizedBox(height: 12),
            const Text('The app trims silence and evens out the level. The '
                'recording stays on this device.'),
            const SizedBox(height: 12),
            CheckboxListTile(
              key: const ValueKey('consent'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _agreed,
              onChanged: (v) => setState(() => _agreed = v ?? false),
              title: const Text('This is my own voice, or I have the '
                  "speaker's permission to copy it."),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        FilledButton(
            key: const ValueKey('explainer-continue'),
            onPressed: _agreed ? () => Navigator.pop(context, true) : null,
            child: const Text('Choose a file')),
      ],
    );
  }
}

class _NameDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String okLabel;
  final String? intro;
  final List<String> notes;

  /// Returns the cleaned name or throws [CloneProfileError].
  final String Function(String) validate;

  const _NameDialog({
    required this.title,
    required this.initial,
    required this.okLabel,
    required this.validate,
    this.intro,
    this.notes = const [],
  });

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _ok() {
    try {
      Navigator.pop(context, widget.validate(_controller.text));
    } on CloneProfileError catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.intro != null) Text(widget.intro!),
          for (final n in widget.notes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $n',
                  style: TextStyle(color: Theme.of(context).colorScheme.tertiary)),
            ),
          TextField(
            key: const ValueKey('voice-name'),
            controller: _controller,
            autofocus: true,
            maxLength: maxProfileNameLength,
            decoration: InputDecoration(labelText: 'Name', errorText: _error),
            onSubmitted: (_) => _ok(),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _ok, child: Text(widget.okLabel)),
      ],
    );
  }
}

class _Limits extends StatelessWidget {
  const _Limits();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    Widget line(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 4), child: Text('• $t', style: style));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      line('English only. Text in other scripts (Telugu, for example) is '
          'skipped with a short pause; use a Telugu voice for it.'),
      line('It is an imitation: timbre and manner come through, but not '
          'perfectly, and it can mispronounce unusual names.'),
      line('Slower than the preset voices, and it needs a lot of memory '
          '(about 300 MB more while it speaks). On a PC it ran about 3 times '
          'faster than real time. Phones have not been measured yet.'),
      line('Speed is changed by the player, not by the model, so it works '
          'like for any other voice.'),
      line('Only copy a voice you have the right to copy. The model weights '
          'are CC BY 4.0 (Kyutai Pocket TTS, as packaged for sherpa-onnx).'),
    ]);
  }
}
