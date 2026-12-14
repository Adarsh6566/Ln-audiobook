import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_services.dart';
import '../services/background_play.dart';
import '../services/disk_usage.dart';
import '../tts/engines.dart';
import 'background_play_card.dart';
import 'clear_audio.dart';
import 'playback_log_screen.dart';
import 'theme.dart';
import 'stats_screen.dart';
import 'trash_screen.dart';
import 'voice_cloning_screen.dart';
import 'voice_lab_screen.dart';
import 'voices_screen.dart';
import 'widgets/app_nav.dart';
import 'widgets/font_manager_sheet.dart';

// Settings: one scrolling page of grouped preferences. Every behaviour
// already existed; only the grouping is new:
//  1. TTS engine         active engine and voice (picked in Voices)
//  2. Playback           speed, continue-to-next
//  3. Reading, Appearance
//  4. Background play    screen-off switch, battery card + status
//  5. Smart features     optional API key (one key covers everything;
//                        there are no per-feature switches in the model)
//  6. Storage and downloads  voice and audio-cache sizes, trash, stats
//  7. Voice management   download/delete voices, Voice Lab (threads, bench)
//  8. Help & about       playback log, version, licences
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _s = AppServices.instance;
  late final _key = TextEditingController(text: _s.settings.apiKey ?? '');
  bool _showKey = false;
  bool? _unrestricted;
  int? _downloadsBytes;
  int? _audioBytes;

  @override
  void initState() {
    super.initState();
    _checkBattery();
    _loadSizes();
  }

  /// Sizes are measured off the build path and shown when they arrive.
  Future<void> _loadSizes() async {
    final downloads = await _s.voice.downloadsBytes();
    final audio = await _s.library.audioBytes();
    if (!mounted) return;
    setState(() {
      _downloadsBytes = downloads;
      _audioBytes = audio;
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) _loadSizes(); // downloads or deletes may have happened
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _checkBattery() async {
    if (!Platform.isAndroid) return;
    try {
      final value = await BackgroundPlay.isUnrestricted();
      if (mounted) setState(() => _unrestricted = value);
    } catch (_) {
      // No system channel here (desktop, tests): the chip stays hidden.
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  static String _speedLabel(double v) =>
      '${v.toStringAsFixed(v == v.roundToDouble() ? 1 : 2)}×';

  static String _appearanceName(String v) => switch (v) {
        'system' => 'System',
        'light' => 'Light',
        'amoled' => 'AMOLED',
        _ => 'Dark',
      };

  String _fontName(String id) => readerFontOptions
      .firstWhere((o) => o.id == id, orElse: () => readerFontOptions.first)
      .name;

  String _backgroundName(String id) => readerBackgroundOptions
      .firstWhere((p) => p.id == id, orElse: () => readerBackgroundOptions.first)
      .name;

  Future<void> _forgetPatterns() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forget saved site patterns?'),
        content: const Text('The AI will look at each site afresh. Later '
            'chapters from known sites will cost a little again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Forget')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _s.recipes.clear();
    if (!context.mounted) return;
    _snack('Site patterns forgotten');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppNav(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([_s.settings, _s.voice, _s.clones]),
        builder: (context, _) {
          final speedValue = readerSpeeds.contains(_s.settings.speed)
              ? _s.settings.speed
              : 1.0;
          final hasKey = _s.settings.hasApiKey;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              const _Section('TTS engine', Icons.record_voice_over_outlined),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.graphic_eq_rounded),
                title: Text('Active voice: ${_s.voice.voice.name}'),
                subtitle: Text(
                    '${engineOfVoice(_s.voice.voice).label} engine · '
                    '${languageName(_s.voice.voice.lang)}'
                    '${_s.voice.installed ? '' : ' · not downloaded yet'}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(const VoicesScreen()),
              ),
              Text(
                'Voices are grouped by engine (Piper, Kitten, Kokoro, '
                'Supertonic). Only the engine of the voice you pick is loaded, '
                'and nothing downloads until you ask.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const _Section('Playback', Icons.headphones_rounded),
              DropdownButtonFormField<double>(
                initialValue: speedValue,
                decoration:
                    const InputDecoration(labelText: 'Default speed'),
                items: [
                  for (final v in readerSpeeds)
                    DropdownMenuItem(value: v, child: Text(_speedLabel(v))),
                ],
                onChanged: (v) {
                  if (v != null) _s.settings.update(speed: v);
                },
              ),
              const SizedBox(height: 4),
              Text(
                'New speed applies from the next sentence.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Continue to the next chapter'),
                subtitle: const Text('Default for newly added novels'),
                value: _s.settings.continuousByDefault,
                onChanged: (v) =>
                    _s.settings.update(continuousByDefault: v),
              ),
              const _Section('Reading', Icons.menu_book_outlined),
              const Text('Reader text face and background. '
                  'Applies on the reading screen.'),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                // An imported font is chosen in the font manager below.
                initialValue:
                    readerFontOptions.any((o) => o.id == _s.settings.readerFont)
                        ? _s.settings.readerFont
                        : null,
                decoration:
                    const InputDecoration(labelText: 'Text face'),
                items: [
                  for (final f in readerFontOptions)
                    DropdownMenuItem(value: f.id, child: Text(f.name)),
                ],
                onChanged: (v) {
                  if (v != null) _s.settings.update(readerFont: v);
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => FontManagerSheet.show(context),
                  icon: const Icon(Icons.font_download_outlined),
                  label: const Text('Imported fonts…'),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in readerBackgroundOptions)
                    ChoiceChip(
                      label: Text(p.name),
                      selected: _s.settings.readerBackground == p.id,
                      onSelected: (v) {
                        if (v) _s.settings.update(readerBackground: p.id);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Backdrop: ${_backgroundName(_s.settings.readerBackground)}. '
                'Face: ${_fontName(_s.settings.readerFont)}.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Titles on covers'),
                subtitle: const Text(
                    'Show the book name on cover art and tiles'),
                value: _s.settings.coverTitles,
                onChanged: (v) => _s.settings.update(coverTitles: v),
              ),
              const _Section('Appearance', Icons.palette_outlined),
              const Text('Midnight Ink is the default: calm and low-glare for '
                  'listening in bed.'),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _s.settings.appearance,
                decoration:
                    const InputDecoration(labelText: 'Appearance'),
                items: const [
                  DropdownMenuItem(value: 'system', child: Text('System')),
                  DropdownMenuItem(value: 'dark', child: Text('Dark')),
                  DropdownMenuItem(value: 'light', child: Text('Light')),
                  DropdownMenuItem(value: 'amoled', child: Text('AMOLED')),
                ],
                onChanged: (v) {
                  if (v != null) _s.settings.update(appearance: v);
                },
              ),
              const SizedBox(height: 4),
              Text(
                'Theme: ${_appearanceName(_s.settings.appearance)}.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 8),
              Text('Accent colour', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in accentOptions)
                    ChoiceChip(
                      avatar: CircleAvatar(
                        backgroundColor: accentSwatch(a.id),
                        radius: 8,
                      ),
                      label: Text(a.name),
                      selected: _s.settings.accent == a.id,
                      onSelected: (v) {
                        if (v) _s.settings.update(accent: a.id);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _s.settings.appFont,
                decoration: const InputDecoration(
                    labelText: 'App font',
                    helperText: 'Titles and menus. Book text has its own '
                        'font under Reading.'),
                items: [
                  for (final f in appFontOptions)
                    DropdownMenuItem(value: f.id, child: Text(f.name)),
                ],
                onChanged: (v) {
                  if (v != null) _s.settings.update(appFont: v);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Match my phone colours'),
                subtitle: const Text(
                    'Material You on Android 12+. Off keeps the brand look.'),
                value: _s.settings.dynamicColor,
                onChanged: (v) => _s.settings.update(dynamicColor: v),
              ),
              const _Section(
                  'Background playback', Icons.battery_charging_full_outlined),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Keep playing with the screen off'),
                subtitle: const Text(
                    'On: reading continues when you lock the phone or switch '
                    'apps. Off: it pauses when the app leaves the screen, and '
                    'Play carries on from the same sentence.'),
                value: _s.settings.backgroundPlayback,
                onChanged: (v) => _s.settings.update(backgroundPlayback: v),
              ),
              // A phone matter: hidden on Windows, and until the check
              // answers on Android. The card below hides itself on Windows.
              if (Platform.isAndroid && _unrestricted != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.battery_std_outlined),
                  title: const Text('Battery optimisation'),
                  subtitle: const Text(
                      'Whether reading keeps going with the screen off'),
                  trailing: Chip(
                    label:
                        Text(_unrestricted! ? 'Allowed' : 'Restricted'),
                    backgroundColor: _unrestricted!
                        ? null
                        : theme.colorScheme.errorContainer,
                  ),
                ),
              const BackgroundPlayCard(alwaysShow: true),
              const _Section('Smart features', Icons.auto_awesome),
              const Text('Everything stays on your device.'),
              const SizedBox(height: 8),
              const Text(
                'Works without a key. One key turns on every smart feature: '
                'chapter finding on new sites, cover text reading and web '
                'search. Get a key at console.anthropic.com (prepaid '
                'credits). The key is stored encrypted on this phone.',
              ),
              const SizedBox(height: 12),
              Row(children: [
                Chip(
                  avatar: Icon(
                    hasKey ? Icons.check : Icons.key_off_outlined,
                    size: 18,
                  ),
                  label: Text(hasKey ? 'Key saved' : 'Not set'),
                ),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _key,
                obscureText: !_showKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Anthropic API key',
                  hintText: 'sk-ant-…',
                  suffixIcon: IconButton(
                    icon:
                        Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showKey = !_showKey),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                FilledButton(
                  onPressed: () async {
                    await _s.settings.setApiKey(_key.text);
                    _snack(_s.settings.hasApiKey ? 'Key saved' : 'Key removed');
                  },
                  child: const Text('Save key'),
                ),
                const SizedBox(width: 8),
                if (_s.settings.hasApiKey)
                  TextButton(
                    onPressed: () async {
                      _key.clear();
                      await _s.settings.setApiKey(null);
                      _snack('Key removed');
                    },
                    child: const Text('Remove'),
                  ),
              ]),
              const SizedBox(height: 8),
              Text(
                'AI only picks which text blocks to read — page text for '
                'chapter finding, page images for OCR, your query for web '
                'search. It never writes story text.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 4),
              Text(
                'Rough cost: about 1–2¢ per new site, 2–3¢ per OCR page; '
                'web search varies. Later chapters from a known site reuse '
                'the saved pattern for free.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const _Section('Storage and downloads', Icons.storage_rounded),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.download_done_outlined),
                title: const Text('Voice downloads'),
                subtitle: Text(_downloadsBytes == null
                    ? 'Measuring…'
                    : '${formatBytes(_downloadsBytes!)} for '
                        '${_s.voice.installedPackCount} downloaded '
                        '${_s.voice.installedPackCount == 1 ? 'model' : 'models'}'
                        ' — manage under Voice management'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Generated audio'),
                subtitle: Text(_audioBytes == null
                    ? 'Measuring…'
                    : '${formatBytes(_audioBytes!)} cached. Your books and '
                        'your place stay; it rebuilds as you listen.'),
                trailing: TextButton(
                  onPressed: () async {
                    if (await confirmAndClearAudio(context)) _loadSizes();
                  },
                  child: const Text('Clear'),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.insights_outlined),
                title: const Text('Listening statistics'),
                subtitle: const Text('Time listened and books finished'),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const StatsScreen())),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_outline),
                title: const Text('Trash'),
                subtitle:
                    const Text('Deleted books rest here for 30 days'),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const TrashScreen())),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.bookmark_remove_outlined),
                title: const Text('Forget saved site patterns'),
                subtitle:
                    const Text('The AI will look at each site afresh'),
                onTap: _forgetPatterns,
              ),
              const _Section('Voice management', Icons.library_music_outlined),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.download_outlined),
                title: const Text('Voices'),
                subtitle: const Text(
                    'Download, delete or add voices; pick the narrator'),
                onTap: () => _open(const VoicesScreen()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.mic_none_rounded),
                title: const Text('Voice cloning'),
                subtitle: Text(_s.clones.profiles.isEmpty
                    ? 'Make a narrator from your own recording'
                    : '${_s.clones.profiles.length} cloned '
                        '${_s.clones.profiles.length == 1 ? 'voice' : 'voices'}'),
                onTap: () => _open(VoiceCloningScreen()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.memory_outlined),
                title: const Text('Voice Lab'),
                subtitle: const Text('Try voices, CPU threads, speed test'),
                onTap: () => _open(const VoiceLabScreen()),
              ),
              const _Section('Help and about', Icons.help_outline),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Playback log'),
                subtitle:
                    const Text('If reading stops by itself, this shows why'),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const PlaybackLogScreen())),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: const Text('Licences'),
                subtitle:
                    const Text('Open-source packages used by this app'),
                onTap: () => showLicensePage(
                    context: context, applicationName: 'Audiobook'),
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.info_outline),
                title: Text('About'),
                // TODO: wire package_info later instead of this hardcoded string.
                subtitle: Text('Version 0.7.1+17'),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text('Audiobook',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final IconData icon;

  const _Section(this.title, this.icon);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 28, 0, 10),
      child: Row(children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Text(title, style: theme.textTheme.titleMedium),
      ]),
    );
  }
}
