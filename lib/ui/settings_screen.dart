import 'package:flutter/material.dart';

import '../services/app_services.dart';
import 'background_play_card.dart';
import 'playback_log_screen.dart';
import 'theme.dart';
import 'voice_lab_screen.dart';
import 'widgets/app_nav.dart';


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

  static String _speedLabel(double v) =>
      '${v.toStringAsFixed(v == v.roundToDouble() ? 1 : 2)}×';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppNav(
      selectedIndex: 2,
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: _s.settings,
        builder: (context, _) {
          final speedValue = readerSpeeds.contains(_s.settings.speed)
              ? _s.settings.speed
              : 1.0;
          final hasKey = _s.settings.hasApiKey;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              const _Section('Playback', Icons.headphones_rounded),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.graphic_eq),
                title: const Text('Voice Lab'),
                subtitle:
                    const Text('Voices, speed benchmark, audio files'),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const VoiceLabScreen())),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Continue to the next chapter'),
                subtitle: const Text('Default for newly added novels'),
                value: _s.settings.continuousByDefault,
                onChanged: (v) =>
                    _s.settings.update(continuousByDefault: v),
              ),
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
              const SizedBox(height: 8),
              const BackgroundPlayCard(alwaysShow: true),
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
              const _Section('Look and feel', Icons.palette_outlined),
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Titles on covers'),
                subtitle: const Text(
                    'Show the book name on cover art and tiles'),
                value: _s.settings.coverTitles,
                onChanged: (v) => _s.settings.update(coverTitles: v),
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
              Row(children: [
                Chip(
                  avatar: Icon(
                    hasKey ? Icons.check : Icons.key_off_outlined,
                    size: 18,
                  ),
                  label: Text(hasKey ? 'Key saved' : 'No key'),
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
                'When used, only the page text and block numbers are sent, '
                'so the chapter can be picked out. The AI never invents '
                'story text.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const _Section('Storage', Icons.storage_rounded),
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
              const SizedBox(height: 4),
              Text(
                'Audio files are managed in Voice Lab (see Playback above).',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const _Section('Help', Icons.help_outline),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.info_outline),
                title: Text('About'),
                // TODO: wire package_info later instead of this hardcoded string.
                subtitle: Text('Version 0.5.0+12'),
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
