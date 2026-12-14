import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_services.dart';
import '../services/disk_usage.dart';
import '../tts/clone_profiles.dart';
import '../tts/custom_voice.dart';
import '../tts/engines.dart';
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
    if (isCloneVoiceId(v.id)) return _deleteClone(context, v);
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

  /// A cloned voice is the user's recording, not a download: deleting it
  /// removes the sample (the shared cloning model stays).
  Future<void> _deleteClone(BuildContext context, Voice v) async {
    final s = AppServices.instance;
    final profile =
        s.clones.profiles.where((p) => p.voiceId == v.id).firstOrNull;
    if (profile == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${v.name}?'),
        content: const Text('The voice and its saved recording are removed '
            'from this device. The cloning model stays; delete it under '
            'Settings → Voice cloning.'),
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
    if (ok == true) await s.clones.delete(profile);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.voice, s.settings, s.clones]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VoiceListView(
            voices: s.settings.allVoices,
            activeId: s.voice.voice.id,
            isInstalled: s.voice.isInstalled,
            progress: s.voice.installing,
            stage: s.voice.stage,
            failedPackId: s.voice.failedPackId,
            bytesOn: s.voice.bytesOn,
            showPhoneNote: Platform.isAndroid,
            onSelect: (v) => _select(context, v),
            onDownload: (v) => s.voice.install(v),
            onCancel: (v) => s.voice.cancelInstall(v.pack),
            onRemove: (v) => _removeWithConfirm(context, v),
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

/// The voice list, grouped by engine, with an "active voice" banner on top.
/// Takes plain data and callbacks (no singletons) so it can be tested alone.
class VoiceListView extends StatelessWidget {
  final List<Voice> voices;
  final String activeId;
  final bool Function(Voice) isInstalled;

  /// Download progress (0..1) by pack id, while a download runs.
  final Map<String, double> progress;
  final InstallStage? stage;

  /// Pack whose last download failed: its row shows Retry.
  final String? failedPackId;

  /// Bytes the voice's download takes on disk; null skips the real size.
  final Future<int> Function(Voice)? bytesOn;

  /// Say on phones that a voice has only been tried on Windows so far.
  final bool showPhoneNote;
  final void Function(Voice) onSelect;
  final void Function(Voice) onDownload;
  final void Function(Voice) onCancel;
  final void Function(Voice) onRemove;

  const VoiceListView({
    super.key,
    required this.voices,
    required this.activeId,
    required this.isInstalled,
    required this.progress,
    this.stage,
    this.failedPackId,
    this.bytesOn,
    this.showPhoneNote = false,
    required this.onSelect,
    required this.onDownload,
    required this.onCancel,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = voices.firstWhere((v) => v.id == activeId,
        orElse: () => voices.first);
    final engine = engineOfVoice(active);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          key: const ValueKey('active-voice'),
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
          child: ListTile(
            leading: Icon(Icons.record_voice_over_rounded,
                color: theme.colorScheme.primary),
            title: Text('Active voice: ${active.name}'),
            subtitle: Text(isInstalled(active)
                ? '${engine.label} engine · ${languageName(active.lang)}'
                : '${engine.label} engine · not downloaded yet'),
          ),
        ),
        for (final (engine, group)
            in groupByEngine(voices, keep: activeId)) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text(engine.label, style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text(engine.blurb,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline)),
          ),
          for (final v in group)
            VoiceTile(
              voice: v,
              selected: v.id == activeId,
              installed: isInstalled(v),
              progress: progress[v.pack.id],
              extracting: stage == InstallStage.extracting,
              failed: failedPackId == v.pack.id,
              bytesOn: bytesOn,
              phoneNote: showPhoneNote && !v.phoneChecked,
              onSelect: () => onSelect(v),
              onDownload: () => onDownload(v),
              onCancel: () => onCancel(v),
              onRemove: () => onRemove(v),
            ),
        ],
      ],
    );
  }
}

class VoiceTile extends StatelessWidget {
  final Voice voice;
  final bool selected;
  final bool installed;
  final double? progress;
  final bool extracting;
  final bool failed;
  final Future<int> Function(Voice)? bytesOn;
  final bool phoneNote;
  final VoidCallback onSelect;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final VoidCallback onRemove;

  const VoiceTile({
    super.key,
    required this.voice,
    required this.selected,
    required this.installed,
    required this.progress,
    this.extracting = false,
    this.failed = false,
    this.bytesOn,
    this.phoneNote = false,
    required this.onSelect,
    required this.onDownload,
    required this.onCancel,
    required this.onRemove,
  });

  Widget _status(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    final lang = languageName(voice.lang);
    if (progress != null) {
      final text = extracting
          ? 'Unpacking…'
          : 'Downloading ${(progress! * 100).round()}% of ${voice.pack.sizeMb} MB';
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$lang · $text', style: style),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: extracting ? null : progress),
      ]);
    }
    if (installed) {
      return FutureBuilder<int>(
        future: bytesOn?.call(voice),
        builder: (context, snap) => Text(
            '$lang · Downloaded'
            '${snap.data != null ? ' · ${formatBytes(snap.data!)} on disk' : ''}',
            style: style),
      );
    }
    if (failed) {
      return Text('$lang · ${voice.pack.sizeMb} MB · Download failed',
          style: style?.copyWith(color: theme.colorScheme.error));
    }
    return Text('$lang · ${voice.pack.sizeMb} MB download · not downloaded',
        style: style);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget action;
    if (progress != null) {
      action = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                  value: extracting ? null : progress, strokeWidth: 3)),
          IconButton(
            tooltip: 'Cancel download (keeps the partial file for resume)',
            icon: const Icon(Icons.close),
            onPressed: onCancel,
          ),
        ],
      );
    } else if (isCloneVoiceId(voice.id)) {
      // A profile is the user's recording: it can always be deleted, and
      // it needs the shared cloning model before it can speak.
      action = Row(mainAxisSize: MainAxisSize.min, children: [
        if (!installed)
          failed
              ? TextButton.icon(
                  onPressed: onDownload,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'))
              : IconButton(
                  tooltip: 'Download the cloning model '
                      '(${voice.pack.sizeMb} MB)',
                  icon: const Icon(Icons.download),
                  onPressed: onDownload),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (_) => onRemove(),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'remove', child: Text('Delete this voice')),
          ],
        ),
      ]);
    } else if (!installed) {
      action = failed
          ? TextButton.icon(
              onPressed: onDownload,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'))
          : IconButton(
              tooltip: 'Download (${voice.pack.sizeMb} MB)',
              icon: const Icon(Icons.download),
              onPressed: onDownload);
    } else {
      action = PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (_) => onRemove(),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'remove', child: Text('Delete download')),
        ],
      );
    }
    return Card(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      child: ListTile(
        leading: Stack(clipBehavior: Clip.none, children: [
          CircleAvatar(
            backgroundColor: theme.colorScheme.surfaceContainerHigh,
            child: Text(voice.lang == 'te' ? 'తె' : 'En',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          if (selected)
            Positioned(
              right: -4,
              bottom: -4,
              child: Icon(Icons.check_circle,
                  size: 18, color: theme.colorScheme.primary),
            ),
        ]),
        title: Row(children: [
          Flexible(child: Text(voice.name)),
          if (selected) ...[
            const SizedBox(width: 8),
            Chip(
              label: const Text('Active'),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              backgroundColor: theme.colorScheme.primary,
              labelStyle: TextStyle(
                  color: theme.colorScheme.onPrimary, fontSize: 11),
            ),
          ],
        ]),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(voice.description),
            const SizedBox(height: 4),
            _status(context),
            if (phoneNote)
              Text('Only tried on a PC so far; not yet checked on phones.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline)),
          ],
        ),
        isThreeLine: true,
        trailing: action,
        onTap: installed ? onSelect : onDownload,
      ),
    );
  }
}
