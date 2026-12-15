import 'package:flutter/material.dart';

import '../ai/ai_config.dart';
import '../ai/ai_provider.dart';
import '../ai/ai_service.dart';
import '../ai/ai_types.dart';
import '../ai/key_store.dart';
import '../services/app_services.dart';
import '../services/settings.dart';

// AI Providers: choose which AI service powers the optional smart features,
// keep a key per provider, pick models, and override the choice per feature.
// Everything here is optional: without a provider the app uses its offline
// methods (basic page detection, on-phone text reading).
//  1. Privacy note
//  2. Providers      one card each; the edited one shows key and model fields
//  3. Features       global default, optional override per feature
//  4. Keys           delete all
class AiProvidersScreen extends StatefulWidget {
  /// Injected in tests; the app uses the global services.
  final Settings? settings;
  final AiService? ai;

  const AiProvidersScreen({super.key, this.settings, this.ai});

  @override
  State<AiProvidersScreen> createState() => _AiProvidersScreenState();
}

class _AiProvidersScreenState extends State<AiProvidersScreen> {
  final _key = TextEditingController();
  late final Settings _settings =
      widget.settings ?? AppServices.instance.settings;
  late final AiService _ai = widget.ai ?? AppServices.instance.ai;
  late String _editing = _settings.ai.activeProvider;
  bool _showKey = false;
  bool _working = false;

  @override
  void dispose() {
    _key.dispose(); // never kept past the screen
    super.dispose();
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _saveKey(AiProvider p) async {
    try {
      await _settings.aiKeys.save(p.id, _key.text);
    } on AiKeyFormatError catch (e) {
      _snack('$e');
      return;
    }
    _key.clear();
    setState(() => _showKey = false);
    _snack('${p.name} key saved. Checking it…');
    await _test(p);
  }

  Future<void> _test(AiProvider p) async {
    setState(() => _working = true);
    final status = await _ai.testConnection(p.id);
    if (!mounted) return;
    setState(() => _working = false);
    _snack(switch (status.state) {
      AiAuthState.ok => status.detail ?? '${p.name}: key accepted.',
      AiAuthState.rejected => '${p.name} rejected this key.',
      _ => status.detail ?? 'Could not check ${p.name}.',
    });
  }

  Future<void> _removeKey(AiProvider p) async {
    final ok = await _confirm('Remove the ${p.name} key?',
        'The key is deleted from this device. Features set to use ${p.name} '
            'go back to the default provider.',
        'Remove');
    if (!ok) return;
    await _settings.aiKeys.remove(p.id);
    await _settings.setAiConfig(_settings.ai.withoutProvider(p.id));
    if (mounted) _snack('${p.name} key removed');
  }

  Future<void> _deleteAll() async {
    final ok = await _confirm(
        'Delete all AI keys?',
        'Every provider key is deleted from this device and AI features '
            'switch back to the offline methods. Your books are not touched.',
        'Delete all');
    if (!ok) return;
    await _settings.aiKeys.deleteAll();
    await _settings.setAiConfig(const AiConfig());
    if (mounted) _snack('All AI keys deleted');
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _pickModel(AiProvider p) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ModelSheet(
          ai: _ai,
          provider: p,
          current: _settings.ai.models[p.id],
          allowAutomatic: true),
    );
    if (picked == null) return;
    await _settings.setAiConfig(
        _settings.ai.withModel(p.id, picked.isEmpty ? null : picked));
  }

  Future<void> _editFeature(AiFeature f) async {
    final withKeys =
        _ai.providers.where((p) => _settings.aiKeys.has(p.id)).toList();
    final choice = await showDialog<Object>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(f.label),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'default'),
            child: const Text('Use the default provider'),
          ),
          if (withKeys.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Text('Add a provider key first to choose another one.'),
            ),
          for (final p in withKeys)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, p),
              child: Text(p.name),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'default') {
      await _settings
          .setAiConfig(_settings.ai.withOverride(f, null));
      return;
    }
    final p = choice as AiProvider;
    final model = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ModelSheet(
          ai: _ai,
          provider: p,
          feature: f,
          current: _settings.ai.overrides[f]?.provider == p.id
              ? _settings.ai.overrides[f]?.model
              : null,
          allowAutomatic: true),
    );
    if (model == null) return;
    final id = model.isEmpty ? p.defaultModelFor(f) : model;
    // Re-checked even though the sheet only offers capable models.
    final problem = _ai.validate(f, p.id, id);
    if (problem != null) {
      _snack(problem);
      return;
    }
    await _settings
        .setAiConfig(_settings.ai.withOverride(f, AiChoice(p.id, id)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('AI Providers')),
      body: ListenableBuilder(
        listenable: Listenable.merge([_settings, _settings.aiKeys, _ai]),
        builder: (context, _) {
          final config = _settings.ai;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Card(
                color: theme.colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.privacy_tip_outlined,
                            color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Text('What gets sent', style: theme.textTheme.titleMedium),
                      ]),
                      const SizedBox(height: 8),
                      const Text(
                        'Smart features are optional. When you use one, the '
                        'content it needs is sent from this device straight to '
                        'the provider you chose, with your own key: page text '
                        'and links for chapter finding, the photo for page '
                        'reading, your search words for web search. There is no '
                        'LN Audiobook server or account in between. Each '
                        'provider has its own privacy terms and billing.',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Keys are stored only in this device’s secure storage '
                        '(Android Keystore; on Windows your user account’s '
                        'encrypted store), never in the settings file. For '
                        'chapter finding the AI only picks which text blocks to '
                        'keep; it never writes story text.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
              ),
              const _Header('Providers', Icons.hub_outlined),
              Text(
                'Set up as many as you like. The one marked active serves every '
                'feature that has no override below.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 8),
              for (final p in _ai.providers) _providerCard(p, config, theme),
              const _Header('Features', Icons.tune),
              for (final f in AiFeature.values) _featureTile(f, config, theme),
              const _Header('Keys', Icons.key_outlined),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_forever_outlined),
                title: const Text('Delete all keys'),
                subtitle: const Text(
                    'Removes every provider key from this device'),
                enabled: _settings.aiKeys.configured.isNotEmpty,
                onTap: _deleteAll,
              ),
            ],
          );
        },
      ),
    );
  }

  // --------------------------------------------------------------- provider

  Widget _providerCard(AiProvider p, AiConfig config, ThemeData theme) {
    final keys = _settings.aiKeys;
    final hasKey = keys.has(p.id);
    final active = config.activeProvider == p.id;
    final open = _editing == p.id;
    final status = _ai.statusOf(p.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(
              active ? Icons.radio_button_checked : Icons.radio_button_off,
              color: active ? theme.colorScheme.primary : null,
            ),
            title: Text(p.name),
            subtitle: Text(_statusLine(hasKey, keys.mask(p.id), status, active)),
            trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() {
              _editing = open ? '' : p.id;
              _key.clear();
              _showKey = false;
            }),
          ),
          if (open) _editor(p, config, theme, hasKey, active, status),
        ],
      ),
    );
  }

  String _statusLine(bool hasKey, String? mask, AiStatus? status, bool active) {
    final parts = <String>[
      if (active) 'Active',
      if (!hasKey) 'No key' else 'Key $mask',
      if (hasKey && status != null)
        switch (status.state) {
          AiAuthState.ok => 'Working',
          AiAuthState.rejected => 'Key rejected',
          AiAuthState.unreachable => 'Not reachable',
          AiAuthState.unknown => 'Not checked',
        }
      else if (hasKey)
        'Not checked',
    ];
    return parts.join(' · ');
  }

  Widget _editor(AiProvider p, AiConfig config, ThemeData theme, bool hasKey,
      bool active, AiStatus? status) {
    final modelId = config.models[p.id];
    final shownModel =
        modelId ?? 'Automatic (the app picks per feature)';
    final model = modelId == null ? null : _ai.modelFor(p.id, modelId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _key,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: hasKey ? 'Replace ${p.name} key' : '${p.name} API key',
              hintText: p.keyHint,
              helperText: hasKey
                  ? 'A key is saved (${_settings.aiKeys.mask(p.id)}). '
                      'The full key is never shown again.'
                  : null,
              suffixIcon: IconButton(
                tooltip: _showKey ? 'Hide' : 'Show',
                icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text('Get a key at ${p.keyUrl.replaceFirst('https://', '')}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              onPressed: _working ? null : () => _saveKey(p),
              child: Text(hasKey ? 'Replace key' : 'Save key'),
            ),
            if (hasKey)
              OutlinedButton(
                onPressed: _working ? null : () => _test(p),
                child: _working
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Test connection'),
              ),
            if (hasKey)
              TextButton(
                  onPressed: _working ? null : () => _removeKey(p),
                  child: const Text('Remove')),
          ]),
          if (status?.detail != null && hasKey) ...[
            const SizedBox(height: 8),
            Text(status!.detail!,
                style: TextStyle(
                    color: status.state == AiAuthState.ok
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.error)),
          ],
          if (hasKey) ...[
            const Divider(height: 28),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Model'),
              subtitle: Text(model == null
                  ? shownModel
                  : '${model.name}${model.summary.isEmpty ? '' : '\n${model.summary}'}'
                      '${model.inferred ? '\nCapabilities assumed from the name.' : ''}'),
              isThreeLine: model != null && model.summary.isNotEmpty,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickModel(p),
            ),
            Text(
              'Automatic uses the model that suits each feature (a small one '
              'for page structure, a stronger one for photos and search).',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 8),
            if (!active)
              FilledButton.tonalIcon(
                onPressed: () => _settings
                    .setAiConfig(config.copyWith(activeProvider: p.id)),
                icon: const Icon(Icons.check),
                label: Text('Use ${p.name} as the active provider'),
              ),
          ],
        ],
      ),
    );
  }

  // --------------------------------------------------------------- features

  Widget _featureTile(AiFeature f, AiConfig config, ThemeData theme) {
    final a = _ai.availability(f);
    final overridden = config.overrides.containsKey(f) &&
        a.choice == config.overrides[f];
    final line = a.ready
        ? '${a.providerName} · ${_ai.modelFor(a.choice!.provider, a.choice!.model).name}'
            '${overridden ? ' (override)' : ''}'
        : a.reason!;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(a.ready ? Icons.check_circle_outline : Icons.block,
          color: a.ready ? null : theme.colorScheme.error),
      title: Text(f.label),
      subtitle: Text('${f.description}\n$line'),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _editFeature(f),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final IconData icon;
  const _Header(this.title, this.icon);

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

/// Pick a model: the provider's live list (fetched on open), else the shipped
/// list, plus a typed-in id. With a [feature], models that lack a capability
/// it needs are shown but cannot be chosen, and a typed id is checked.
/// Pops with the model id, '' for "automatic", or null on cancel.
class _ModelSheet extends StatefulWidget {
  final AiService ai;
  final AiProvider provider;
  final AiFeature? feature;
  final String? current;
  final bool allowAutomatic;

  const _ModelSheet({
    required this.ai,
    required this.provider,
    this.feature,
    this.current,
    this.allowAutomatic = false,
  });

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  final _custom = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _customError;

  @override
  void initState() {
    super.initState();
    if (!widget.ai.hasLiveModels(widget.provider.id)) _refresh();
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.ai.refreshModels(widget.provider.id);
    } on AiError catch (e) {
      _error = '$e Showing the built-in list.';
    }
    if (mounted) setState(() => _loading = false);
  }

  String? _blocked(AiModel m) {
    final f = widget.feature;
    if (f == null) return null;
    return widget.ai.validate(f, widget.provider.id, m.id) == null
        ? null
        : 'No ${f.needs.where((c) => !m.capabilities.contains(c)).map((c) => c.label.toLowerCase()).join(' / ')}';
  }

  void _useCustom() {
    final id = _custom.text.trim();
    if (id.isEmpty || RegExp(r'\s').hasMatch(id)) {
      setState(() => _customError = 'Enter a model ID with no spaces.');
      return;
    }
    final f = widget.feature;
    final problem =
        f == null ? null : widget.ai.validate(f, widget.provider.id, id);
    if (problem != null) {
      setState(() => _customError = problem);
      return;
    }
    Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final models = widget.ai.cachedModels(widget.provider.id);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          ListTile(
            title: Text('${widget.provider.name} model'),
            subtitle: Text(widget.feature == null
                ? (widget.ai.hasLiveModels(widget.provider.id)
                    ? 'Live list from ${widget.provider.name}'
                    : 'Built-in list')
                : 'For ${widget.feature!.label}. Needs: '
                    '${widget.feature!.needs.map((c) => c.label.toLowerCase()).join(', ')}'),
            trailing: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    tooltip: 'Refresh list',
                    icon: const Icon(Icons.refresh),
                    onPressed: _refresh),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          Expanded(
            child: ListView(
              controller: scroll,
              children: [
                if (widget.allowAutomatic)
                  ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: const Text('Automatic'),
                    subtitle: const Text('The app picks a model for each feature'),
                    selected: widget.current == null,
                    onTap: () => Navigator.pop(context, ''),
                  ),
                for (final m in models)
                  Builder(builder: (context) {
                    final why = _blocked(m);
                    return ListTile(
                      enabled: why == null,
                      selected: widget.current == m.id,
                      title: Text(m.name),
                      subtitle: Text([
                        if (m.name != m.id) m.id,
                        if (m.summary.isNotEmpty) m.summary,
                        ?why,
                      ].join('\n')),
                      isThreeLine: m.name != m.id && (m.summary.isNotEmpty || why != null),
                      onTap: why == null ? () => Navigator.pop(context, m.id) : null,
                    );
                  }),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Custom model ID', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _custom,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              hintText: widget.provider.defaultModelFor(
                                  widget.feature ?? AiFeature.chapterFinding),
                              errorText: _customError,
                              errorMaxLines: 3,
                            ),
                            onChanged: (_) => setState(() => _customError = null),
                            onSubmitted: (_) => _useCustom(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(onPressed: _useCustom, child: const Text('Use')),
                      ]),
                      const SizedBox(height: 4),
                      Text(
                        'What a custom model can do is assumed from its name; if '
                        'it cannot do what a feature needs, the request fails '
                        'with the provider’s message.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
