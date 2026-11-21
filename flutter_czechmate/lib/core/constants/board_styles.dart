import 'package:flutter/material.dart';

/// Styles offered in Settings. Wood mirrors the physical board; slate is the
/// cooler high-contrast alternative. Older stored styles fall back to wood.
const List<String> kOfferedBoardStyles = ['wooden', 'slate'];

/// Settings value to persist for [raw].
///
/// Returns [raw] when it is `wooden` or `slate`. Every other string,
/// including retired styles such as `midnight`, returns `wooden` so the
/// settings screen only offers the current pair.
String offeredBoardStyle(String raw) =>
    kOfferedBoardStyles.contains(raw) ? raw : 'wooden';

/// Square and highlight colors for one board style.
///
/// Highlight colors are shared across styles. Square fills change with the
/// style name passed to [BoardStyleColors.fromRaw].
class BoardStyleColors {
  /// Light-square fill.
  final Color light;

  /// Dark-square fill.
  final Color dark;

  /// Overlay for the selected square.
  final Color selected;

  /// Overlay for the last-move squares.
  final Color lastMove;

  /// Overlay for an illegal placement.
  final Color error;

  /// Creates a palette. All channels are required and stored as given.
  const BoardStyleColors({
    required this.light,
    required this.dark,
    required this.selected,
    required this.lastMove,
    required this.error,
  });

  /// Palette for a stored style name.
  ///
  /// Known names are `wooden`, `slate`, and the retired styles still decoded
  /// so an old preference keeps its colors: `modernDark`, `iceBlue`,
  /// `forestGreen`, `marbleGray`, `midnight`, and `coral`. Any other string
  /// uses the wooden palette. Does not throw.
  static BoardStyleColors fromRaw(String raw) {
    const valid = Color(0x738FB3E8);
    const last = Color(0x66F2D27A);
    const err = Color(0x8CF29A8F);

    switch (raw) {
      case 'modernDark':
        return const BoardStyleColors(light: Color(0xFFE0E0E0), dark: Color(0xFF616161), selected: valid, lastMove: last, error: err);
      case 'iceBlue':
        return const BoardStyleColors(light: Color(0xFFE3F2FD), dark: Color(0xFF90CAF9), selected: valid, lastMove: last, error: err);
      case 'forestGreen':
        return const BoardStyleColors(light: Color(0xFFF1F8E9), dark: Color(0xFF81C784), selected: valid, lastMove: last, error: err);
      case 'marbleGray':
        return const BoardStyleColors(light: Color(0xFFEEEEEE), dark: Color(0xFFBDBDBD), selected: valid, lastMove: last, error: err);
      case 'midnight':
        return const BoardStyleColors(light: Color(0xFF9E9E9E), dark: Color(0xFF212121), selected: valid, lastMove: last, error: err);
      case 'coral':
        return const BoardStyleColors(light: Color(0xFFFFEBEE), dark: Color(0xFFE57373), selected: valid, lastMove: last, error: err);
      case 'slate':
        return const BoardStyleColors(light: Color(0xFFECEFF1), dark: Color(0xFF78909C), selected: valid, lastMove: last, error: err);
      case 'wooden':
      default:
        // default wooden fallback
        return const BoardStyleColors(
          light: Color(0xFFF0D9B5), 
          dark: Color(0xFFB58863), 
          selected: valid, 
          lastMove: last, 
          error: err
        );
    }
  }
}
