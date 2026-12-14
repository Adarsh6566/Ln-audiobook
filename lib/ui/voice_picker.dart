import 'package:flutter/material.dart';

import '../services/app_services.dart';
import '../tts/custom_voice.dart';
import '../tts/voice_pack.dart';

/// Every available narrator: download, select, remove, or add one from a
/// Hugging Face link.
class VoicePicker extends StatelessWidget {
  /// Choose for the open book only: no app-wide change, and audio already
  /// on disk is kept (each chapter folder is stamped with its voice).
  final bool perBook;

  const VoicePicker({super.key, this.perBook = false});

  Future<void> _select(BuildContext context, Voice v) async {
    final s = AppServices.instance;
    if (s.voice.voice.id == v.id) return;
    final book = s.reader.book;
    if (perBook && book != null) {
      if (!s.voice.isInstalled(v)) return; // download first, then pick
      await s.reader.close();
      book.voiceId = v.id;
      await s.library.save();
      // Reopened paused at the same sentence; open() applies the book's voice.
      await s.reader.open(book, autoplay: false);
      s.voice.prewarm();
      return;
    }
    // Audio already generated was spoken by the old voice: drop it.
    await s.reader.close();
    await s.library.deleteAudio();
    await s.voice.select(v);
    s.voice.prewarm();
  }

  /// Deleting a download shared with another voice (e.g. Sam and Ava
  /// share one pack) uninstalls it for both, so say so first.
  Future<void> _removeWithConfirm(BuildContext context, Voice v) async {
    final s = AppServices.instance;
    final sharers = [
      for (final o in s.settings.allVoices)
        if (o.id != v.id && o.pack.id == v.pack.id) o.name,
    ];
    if (sharers.isNotEmpty && context.mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Delete ${v.name}?'),
          content: Text('This download is also used by '
              '${sharers.join(', ')}. Deleting it removes the voice for '
              'them too.'),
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
      if (ok != true) return;
    }
    await s.voice.remove(v);
    if (s.settings.customVoices.any((c) => c.id == v.id)) {
      await s.settings.removeCustomVoice(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.voice, s.settings]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final v in s.settings.allVoices)
            _VoiceTile(
              voice: v,
              selected: s.voice.voice.id == v.id,
              installed: s.voice.isInstalled(v),
              progress: s.voice.installing[v.pack.id],
              onSelect: () => _select(context, v),
              onDownload: () => s.voice.install(v),
              onCancel: () => s.voice.cancelInstall(v.pack),
              onRemove: () => _removeWithConfirm(context, v),
            ),
          if (s.voice.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(s.voice.error!,
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _addFromLink(context),
            icon: const Icon(Icons.add_link),
            label: const Text('Add a voice from a Hugging Face link'),
          ),
        ],
      ),
    );
  }

  Future<void> _addFromLink(BuildContext context) async {
    final s = AppServices.instance;
    final link = TextEditingController();
    final speaker = TextEditingController(text: '0');
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add a voice'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Paste a Hugging Face link to a sherpa-onnx voice '
                '(Piper, Kitten, Kokoro or Supertonic), e.g. '
                'huggingface.co/csukuangfj/vits-piper-en_US-ryan-medium'),
            const SizedBox(height: 8),
            const Text(
                'Only install voices you trust: models run as native '
                'code on your phone. Voice licences are not checked by '
                'this app.'),
            TextField(
                controller: link,
                decoration: const InputDecoration(labelText: 'Link')),
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Name (optional)')),
            TextField(
                controller: speaker,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Speaker number (multi-voice models)')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = parseHfRepo(link.text);
      if (repo == null) throw const CustomVoiceError('That is not a Hugging Face link.');
      final pack = detectVoicePackAnywhere(repo, await listHfRepo(repo));
      if (pack.sizeMb > maxUnaskedDownloadMb && context.mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Large download'),
            content: Text(
                'This voice is about ${pack.sizeMb} MB. Download it anyway?'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Download')),
            ],
          ),
        );
        if (proceed != true) return;
      }
      final sid = int.tryParse(speaker.text.trim()) ?? 0;
      final voice = Voice(
        id: '${pack.id}#$sid',
        name: name.text.trim().isEmpty ? repo.split('/').last : name.text.trim(),
        description: 'Added from huggingface.co/$repo',
        pack: pack,
        speakerId: sid,
        lang: pack.language == 'Telugu' ? 'te' : 'en',
      );
      await s.settings.addCustomVoice(voice);
      messenger.showSnackBar(SnackBar(
          content: Text('Added ${voice.name} (${pack.model.name}, '
              '${pack.sizeMb} MB). Tap Download to fetch it.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

class _VoiceTile extends StatelessWidget {
  final Voice voice;
  final bool selected;
  final bool installed;
  final double? progress;
  final VoidCallback onSelect;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final VoidCallback onRemove;

  const _VoiceTile({
    required this.voice,
    required this.selected,
    required this.installed,
    required this.progress,
    required this.onSelect,
    required this.onDownload,
    required this.onCancel,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final Widget action;
    if (progress != null) {
      action = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(value: progress, strokeWidth: 3)),
          IconButton(
            tooltip: 'Cancel download (keeps the partial file for resume)',
            icon: const Icon(Icons.close),
            onPressed: onCancel,
          ),
        ],
      );
    } else if (!installed) {
      action = IconButton(
          tooltip: 'Download (${voice.pack.sizeMb} MB)',
          icon: const Icon(Icons.download),
          onPressed: onDownload);
    } else {
      action = PopupMenuButton<String>(
        onSelected: (_) => onRemove(),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'remove', child: Text('Delete download')),
        ],
      );
    }
    return Card(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      child: ListTile(
        leading: Stack(clipBehavior: Clip.none, children: [
          CircleAvatar(
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Text(voice.lang == 'te' ? 'తె' : 'En',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          if (selected)
            Positioned(
              right: -4,
              bottom: -4,
              child: Icon(Icons.check_circle,
                  size: 18, color: Theme.of(context).colorScheme.primary),
            ),
        ]),
        title: Text(voice.name),
        subtitle: Text(voice.description),
        isThreeLine: true,
        trailing: action,
        onTap: installed ? onSelect : onDownload,
      ),
    );
  }
}
