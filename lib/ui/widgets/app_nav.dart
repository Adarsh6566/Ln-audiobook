/// Screen shell shared by the shelf and settings: a Scaffold that docks the
/// [MiniPlayer] at the bottom so "now playing" stays one tap away.
///
/// There is deliberately no bottom tab bar. The old Shelf / Add / Settings
/// bar duplicated the Add button and the Settings icon already on the shelf,
/// and pushed Settings as a fake "tab"; two ways to do each thing made the
/// app feel scattered. Add is the shelf's floating button, Settings the
/// app-bar icon, and Back always returns the way you came.
library;

import 'package:flutter/material.dart';

import 'mini_player.dart';

class AppNav extends StatelessWidget {
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? floatingActionButton;

  const AppNav({
    super.key,
    required this.body,
    this.appBar,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      body: body,
      // Collapses to nothing when no book is loaded.
      bottomNavigationBar: const SafeArea(child: MiniPlayer()),
    );
  }
}
