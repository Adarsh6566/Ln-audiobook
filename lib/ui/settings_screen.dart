import 'package:flutter/material.dart';

import '../services/app_services.dart';
import 'background_play_card.dart';
import 'playback_log_screen.dart';
import 'theme.dart';
import 'voice_picker.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _s = AppServices.instance;
  late final _key = TextEditingController(text: _s.settings.apiKey ?? '');
  bool _showKey = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: _s.settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            const _Section('Narrator voice', Icons.record_voice_over_rounded),
            const Text('Tap a voice to download it, tap again to use it. '
                'Try them in the Voice Lab.'),
            const SizedBox(height: 8),
            const VoicePicker(),
            const SizedBox(height: 16),
            const Text('CPU threads for the voice. More is usually faster; '
                'try the Voice Lab to compare on your phone.'),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('1')),
                ButtonSegment(value: 2, label: Text('2')),
                ButtonSegment(value: 4, label: Text('4')),
                ButtonSegment(value: 6, label: Text('6')),
              ],
              selected: {_s.settings.threads},
              onSelectionChanged: (v) async {
                await _s.settings.update(threads: v.first);
                _s.voice.setThreads(v.first);
              },
            ),
            const _Section('Look and feel', Icons.palette_outlined),
            const Text('Midnight Ink is the default: calm and low-glare for '
                'listening in bed.'),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'system', label: Text('System')),
                ButtonSegment(value: 'dark', label: Text('Dark')),
                ButtonSegment(value: 'light', label: Text('Light')),
                ButtonSegment(value: 'amoled', label: Text('AMOLED')),
              ],
              selected: {_s.settings.appearance},
              onSelectionChanged: (v) =>
                  _s.settings.update(appearance: v.first),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in accentOptions)
                  ChoiceChip(
                    label: Text(a.name),
                    selected: _s.settings.accent == a.id,
                    onSelected: (v) {
                      if (v) _s.settings.update(accent: a.id);
                    },
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Match my phone colours'),
              subtitle: const Text(
                  'Material You on Android 12+. Off keeps the brand look.'),
              value: _s.settings.dynamicColor,
              onChanged: (v) => _s.settings.update(dynamicColor: v),
            ),
            const _Section('Reading', Icons.menu_book_outlined),
            const Text('Reader text face and background. '
                'Applies on the reading screen.'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _s.settings.readerFont,
              decoration: const InputDecoration(labelText: 'Text face'),
              items: [
                for (final f in readerFontOptions)
                  DropdownMenuItem(value: f.id, child: Text(f.name)),
              ],
              onChanged: (v) {
                if (v != null) _s.settings.update(readerFont: v);
              },
            ),
            const SizedBox(height: 8),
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
            const _Section('Playback', Icons.headphones_rounded),
            const BackgroundPlayCard(alwaysShow: true),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Continue to the next chapter'),
              subtitle: const Text('Default for newly added novels'),
              value: _s.settings.continuousByDefault,
              onChanged: (v) => _s.settings.update(continuousByDefault: v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Playback log'),
              subtitle: const Text('If reading stops by itself, this shows why'),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const PlaybackLogScreen())),
            ),
            const _Section('AI story finder (optional)', Icons.auto_awesome),
            const Text(
              'Works without it. On a site the app hasn\'t seen before, Claude '
              'Haiku 4.5 can pick out the chapter and skip author notes, '
              'Patreon plugs, menus and comments. It costs about 1–2 US cents '
              'per new site; later chapters from the same site use the saved '
              'pattern for free. Get a key at console.anthropic.com (prepaid '
              'credits). The key is stored encrypted on this phone.',
            ),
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
                  icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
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
            const _Section('Storage', Icons.storage_rounded),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear generated audio'),
              subtitle: const Text('It is regenerated when needed'),
              onTap: () async {
                await _s.reader.close();
                await _s.library.deleteAudio();
                _snack('Generated audio cleared');
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.bookmark_remove_outlined),
              title: const Text('Forget saved site patterns'),
              subtitle: const Text('The AI will look at each site afresh'),
              onTap: () async {
                await _s.recipes.clear();
                _snack('Site patterns forgotten');
              },
            ),
            const SizedBox(height: 8),
            Center(
              child: Text('Audiobook',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline)),
            ),
          ],
        ),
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
