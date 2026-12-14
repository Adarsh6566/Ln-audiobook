import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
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
        // The user turned screen-off playback off: pause instead of carrying
        // on in the background. The position was just saved, so Play resumes.
        if (!s.settings.backgroundPlayback) s.reader.pauseForBackground();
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
    // Material You seeds, when the user opts in (Android 12+ only).
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => ListenableBuilder(
        listenable: AppServices.instance.settings,
        builder: (context, _) {
          final s = AppServices.instance.settings;
          final amoled = s.appearance == 'amoled';
          final themes = appThemes(
            appearance: s.appearance,
            accent: s.accent,
            appFont: s.appFont,
            // AMOLED keeps true blacks; dynamic colour would wash them out.
            lightDynamic: s.dynamicColor && !amoled && Platform.isAndroid
                ? lightDynamic
                : null,
            darkDynamic: s.dynamicColor && !amoled && Platform.isAndroid
                ? darkDynamic
                : null,
          );
          return MaterialApp(
            title: 'Audiobook',
            theme: themes.light,
            darkTheme: themes.dark,
            themeMode: themeModeFor(s.appearance),
            navigatorKey: _navigator,
            home: const LibraryScreen(),
          );
        },
      ),
    );
  }
}
