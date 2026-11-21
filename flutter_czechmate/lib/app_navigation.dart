import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_providers.dart';
import 'features/analysis/analysis_screen.dart';
import 'features/connection/board_discovery_screen.dart';

/// Bottom navigation order. Analysis is a second layer of Play, not a tab.
class AppMainTab {
  AppMainTab._();
  /// The game.
  ///
  /// Compile-time constant. Type `int`.
  static const int game = 0;
  /// The train.
  ///
  /// Compile-time constant. Type `int`.
  static const int train = 1;
  /// The settings.
  ///
  /// Compile-time constant. Type `int`.
  static const int settings = 2;
  /// The count.
  ///
  /// Compile-time constant. Type `int`.
  static const int count = 3;
}

/// Like `BoardDiscoveryView` in the sheet from the Game tab — not the bottom tab.
Future<void> pushBoardDiscoveryRoute(
  BuildContext context, {
  bool autoStartBleScan = true,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => BoardDiscoveryScreen(autoStartBleScan: autoStartBleScan),
    ),
  );
}

/// Pushes the analysis screen.
///
/// Uses a `MaterialPageRoute` whose builder returns `AnalysisScreen`. The future
/// completes when that route is popped. Takes [context].
Future<void> pushAnalysisRoute(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => const AnalysisScreen()),
  );
}

/// Switches to Play and closes any pushed layers (analysis, settings pages).
void focusPlayTab(WidgetRef ref, BuildContext context) {
  ref.read(mainNavTabIndexProvider.notifier).state = AppMainTab.game;
  if (!context.mounted) return;
  Navigator.of(context).popUntil((route) => route.isFirst);
}

/// After a successful connection from [BoardDiscoveryScreen], switch to Play and close the dialog.
void closeBoardDiscoveryAndFocusPlay(WidgetRef ref, BuildContext context) {
  ref.read(mainNavTabIndexProvider.notifier).state = AppMainTab.game;
  if (!context.mounted) return;
  final nav = Navigator.of(context);
  if (nav.canPop()) nav.pop();
}
