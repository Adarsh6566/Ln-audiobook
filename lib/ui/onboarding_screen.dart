/// First-run onboarding: welcome, pick a voice, add a first book.
///
/// Shown inline on the library shelf while the shelf is empty and
/// [Settings.onboarded] is false. Finishing the last step or tapping Skip
/// persists `onboarded` so the regular empty shelf takes over afterwards.
library;

import 'package:flutter/material.dart';

import '../services/app_services.dart';
import 'library_screen.dart'
    show importFile, openAddLink, openFindBook, openPhotoImport;
import 'voice_picker.dart';

/// Three short steps on one screen; Back/Next/Skip stay visible throughout.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  /// 0 = welcome, 1 = voice, 2 = add a book.
  int _step = 0;

  Future<void> _finish() async {
    await AppServices.instance.settings.update(onboarded: true);
  }

  void _next() {
    if (_step >= 2) {
      _finish();
    } else {
      setState(() => _step++);
    }
  }

  void _back() {
    if (_step > 0) setState(() => _step--);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Step ${_step + 1} of 3',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: (_step + 1) / 3),
          const SizedBox(height: 24),
          switch (_step) {
            0 => const _WelcomeStep(),
            1 => const _VoiceStep(),
            _ => const _AddBookStep(),
          },
          const SizedBox(height: 24),
          Row(
            children: [
              TextButton(
                onPressed: _finish,
                child: const Text('Skip'),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: _step > 0 ? _back : null,
                child: const Text('Back'),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: _next,
                child: Text(_step >= 2 ? 'Finish' : 'Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Step 1: what the app is for. Kept device-neutral (phones and Windows).
class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.primaryContainer,
          ),
          child: Icon(Icons.headphones_rounded,
              size: 56, color: scheme.onPrimaryContainer),
        ),
        const SizedBox(height: 24),
        Text(
          'Books read aloud, entirely on your phone.',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Everything stays on your device.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Step 2: pick a narrator with the regular voice list, unchanged.
class _VoiceStep extends StatelessWidget {
  const _VoiceStep();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Choose a voice',
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Tap a voice to download it (60-150 MB); Wi-Fi recommended.',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        const VoicePicker(),
      ],
    );
  }
}

/// Step 3: three ways onto the shelf, plus a smaller photos-of-pages row.
class _AddBookStep extends StatelessWidget {
  const _AddBookStep();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget tile({
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return Card(
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: Icon(icon),
          ),
          title: Text(title,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle),
          onTap: onTap,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add your first book',
            style: theme.textTheme.headlineSmall),
        const SizedBox(height: 12),
        tile(
          icon: Icons.search,
          title: 'Find a book',
          subtitle: 'Search free libraries and story sites by name',
          onTap: () => openFindBook(context),
        ),
        tile(
          icon: Icons.add_link,
          title: 'Paste a link',
          subtitle: 'Paste a web novel chapter address',
          onTap: () => openAddLink(context),
        ),
        tile(
          icon: Icons.menu_book,
          title: 'Import a file',
          subtitle: 'Pick a PDF or EPUB file from your device',
          onTap: () => importFile(context),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.document_scanner_outlined,
              color: scheme.onSurfaceVariant),
          title: Text(
            'Photos of pages',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: const Text('Use photos of printed pages'),
          onTap: () => openPhotoImport(context),
        ),
      ],
    );
  }
}
