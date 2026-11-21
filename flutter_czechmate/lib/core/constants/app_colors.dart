import 'package:flutter/material.dart';

/// Shared chess-square colors, aligned with the iOS theme tokens.
///
/// Values are fixed ARGB constants. Highlight colors use a partial alpha so
/// the underlying square wood or slate still shows through.
abstract final class AppColors {
  /// Light-square fill (cream).
  static const lightSquare = Color(0xFFEED9B5);

  /// Dark-square fill (walnut).
  static const darkSquare = Color(0xFFB58863);

  /// Translucent gold wash for the last-move squares.
  static const lastMove = Color(0x66F2D27A);

  /// Translucent blue wash for legal destination squares.
  static const validMove = Color(0x738FB3E8);

  /// Translucent red wash for an illegal or rejected placement.
  static const badMove = Color(0x8CF29A8F);
}
