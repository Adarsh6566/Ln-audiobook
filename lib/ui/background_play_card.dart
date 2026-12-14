import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_services.dart';
import '../services/background_play.dart';

/// Asks to be exempt from battery optimisation so reading keeps going with
/// the screen off. Hidden once granted unless [alwaysShow] (Settings).
class BackgroundPlayCard extends StatefulWidget {
  final bool alwaysShow;

  const BackgroundPlayCard({super.key, this.alwaysShow = false});

  @override
  State<BackgroundPlayCard> createState() => _BackgroundPlayCardState();
}

class _BackgroundPlayCardState extends State<BackgroundPlayCard> {
  bool? _unrestricted;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _check();
    // Re-check after coming back from the system dialog / settings page.
    _lifecycle = AppLifecycleListener(onResume: _check);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    bool value;
    try {
      value = await BackgroundPlay.isUnrestricted();
    } catch (_) {
      value = true; // Not on Android (tests, desktop): nothing to ask.
    }
    if (mounted) setState(() => _unrestricted = value);
  }

  @override
  Widget build(BuildContext context) {
    final ok = _unrestricted;
    // A phone matter: on Windows nothing stops the app in the background.
    final settings = AppServices.instance.settings;
    if (!Platform.isAndroid || ok == null || (ok && !widget.alwaysShow)) {
      return const SizedBox.shrink();
    }
    // Closed with the X: never nag again from the shelf. Settings still shows it.
    if (!widget.alwaysShow &&
        (settings.backgroundPromptDismissed || !settings.backgroundPlayback)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Card(
      color: ok ? null : theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(ok ? Icons.check_circle : Icons.battery_alert),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    ok ? 'Background playback allowed'
                        : 'Keep reading with the screen off',
                    style: theme.textTheme.titleMedium),
              ),
              if (!widget.alwaysShow)
                IconButton(
                  tooltip: 'Not now',
                  icon: const Icon(Icons.close),
                  onPressed: () => settings.update(backgroundPromptDismissed: true),
                ),
            ]),
            const SizedBox(height: 8),
            Text(ok
                ? 'Reading continues when you leave the app or lock the phone. '
                    'It stops only when you pause, a call comes in (it resumes '
                    'afterwards), or another app plays audio. If it still '
                    'stops, also turn on "Allow background activity" in the '
                    'app\'s battery settings.'
                : 'Some phones stop apps in the background to save battery, '
                    'which would cut off reading when the screen turns off. '
                    'Allowing it only lets Audiobook keep playing the book you '
                    'started; it does nothing while you are not listening. '
                    'You can skip this and change it later in Settings.'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              if (!ok)
                FilledButton(
                  onPressed: BackgroundPlay.requestUnrestricted,
                  child: const Text('Allow'),
                ),
              TextButton(
                onPressed: BackgroundPlay.openAppSettings,
                child: const Text('App battery settings'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
