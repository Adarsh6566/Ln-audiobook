/// Bottom navigation shell: a Scaffold wrapper shared by the shelf and
/// settings screens so the [MiniPlayer] and the tab bar persist across
/// them. Bottom-up the bar shows the mini-player docked directly above a
/// Material 3 [NavigationBar] with Shelf / Add / Settings destinations.
/// Tapping Add opens the add sheet without changing tab.
library;

import 'package:flutter/material.dart';

import '../library_screen.dart';
import '../settings_screen.dart';
import 'add_sheet.dart';
import 'mini_player.dart';

/// Persistent bottom navigation: [selectedIndex] is 0 for the shelf,
/// 1 for Add (momentary action, never a selected tab), 2 for settings.
class AppNav extends StatelessWidget {
  final Widget body;
  final int selectedIndex;
  final PreferredSizeWidget? appBar;
  final Widget? floatingActionButton;

  const AppNav({
    super.key,
    required this.body,
    required this.selectedIndex,
    this.appBar,
    this.floatingActionButton,
  });

  void _onTap(BuildContext context, int index) {
    // Add is an action, not a tab: open the sheet, stay where we are.
    if (index == 1) {
      showAddSheet(context);
      return;
    }
    // Already there: nothing to do (avoids pushing a duplicate route).
    if (index == selectedIndex) return;
    if (index == 0) {
      // Back to the shelf: drop everything above it so Back exits
      // the app instead of replaying the tab history.
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LibraryScreen()),
        (route) => false,
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      body: body,
      // Mini-player docked directly above the tab bar. It collapses to
      // nothing when there is no active book, so the bar sits at the
      // bottom on its own.
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: selectedIndex,
            onDestinationSelected: (i) => _onTap(context, i),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Shelf',
              ),
              NavigationDestination(
                icon: Icon(Icons.add_circle_outline),
                selectedIcon: Icon(Icons.add_circle),
                label: 'Add',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'Settings',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
