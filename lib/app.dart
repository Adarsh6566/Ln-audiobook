import 'package:flutter/material.dart';

import 'services/app_services.dart';
import 'services/share_intents.dart';
import 'ui/library_screen.dart';
import 'ui/theme.dart';

class AudiobookApp extends StatefulWidget {
  const AudiobookApp({super.key});

  @override
  State<AudiobookApp> createState() => _AudiobookAppState();
}

class _AudiobookAppState extends State<AudiobookApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Links shared from Chrome open straight into "Add web link".
    ShareIntents.listen((link) {
      final context = _navigator.currentContext;
      if (context != null) openAddLink(context, url: link);
    });
    // Save the listening position whenever the app leaves the foreground.
    final s = AppServices.instance;
    _lifecycle = AppLifecycleListener(
      onHide: () {
        s.playbackLog.add('App in the background (or screen off)');
        s.reader.savePosition();
      },
      onShow: () => s.playbackLog.add('App in the foreground'),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppServices.instance.settings,
      builder: (context, _) {
        final themeId = AppServices.instance.settings.theme;
        return MaterialApp(
          title: 'Audiobook',
          theme: themeFor(themeId, Brightness.light),
          darkTheme: themeFor(themeId, Brightness.dark),
          themeMode: themeModeFor(themeId),
          navigatorKey: _navigator,
          home: const LibraryScreen(),
        );
      },
    );
  }
}
