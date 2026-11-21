import 'package:flutter/material.dart';

/// Named presets for eval and timing charts (report, analysis, PNG export).
enum ChartPalettePreset {
  /// Colors taken from the active [ColorScheme].
  theme,

  /// Fixed high-saturation pink, cyan, yellow, and violet.
  neon,

  /// Fixed orange, pink, amber, and deep purple.
  sunset,

  /// Fixed green and blue.
  ocean,

  /// User-picked colors stored beside the preset name.
  ///
  /// [ChartPaletteColors.forPreset] does not receive those colors and returns
  /// [ChartPaletteColors.neon] for this value.
  custom;

  /// Parses a stored [Enum.name], or [ChartPalettePreset.theme].
  ///
  /// Null, empty, and unknown strings return [ChartPalettePreset.theme].
  static ChartPalettePreset fromStorage(String? raw) {
    if (raw == null || raw.isEmpty) return theme;
    for (final v in ChartPalettePreset.values) {
      if (v.name == raw) return v;
    }
    return theme;
  }
}

/// Four series colors for the eval line, the cumulative line, and the two bars.
@immutable
class ChartPaletteColors {
  /// All four colors are required. Alpha is preserved.
  const ChartPaletteColors({
    required this.evalLine,
    required this.cumulative,
    required this.barWhite,
    required this.barBlack,
  });

  /// Evaluation sparkline.
  final Color evalLine;

  /// Cumulative think-time line.
  final Color cumulative;

  /// Bar for White.
  final Color barWhite;

  /// Bar for Black.
  final Color barBlack;

  /// Default vibrant coordinated palette.
  static const neon = ChartPaletteColors(
    evalLine: Color(0xFFFF2D95),
    cumulative: Color(0xFF00E5FF),
    barWhite: Color(0xFFFFEA00),
    barBlack: Color(0xFFB388FF),
  );

  /// Fixed sunset palette. See [ChartPalettePreset.sunset].
  static const sunset = ChartPaletteColors(
    evalLine: Color(0xFFFF6D00),
    cumulative: Color(0xFFFF4081),
    barWhite: Color(0xFFFFD740),
    barBlack: Color(0xFF7C4DFF),
  );

  /// Fixed ocean palette. See [ChartPalettePreset.ocean].
  static const ocean = ChartPaletteColors(
    evalLine: Color(0xFF00E676),
    cumulative: Color(0xFF2979FF),
    barWhite: Color(0xFF69F0AE),
    barBlack: Color(0xFF448AFF),
  );

  /// Copy that replaces only the colors passed as non-null.
  ChartPaletteColors copyWith({
    Color? evalLine,
    Color? cumulative,
    Color? barWhite,
    Color? barBlack,
  }) {
    return ChartPaletteColors(
      evalLine: evalLine ?? this.evalLine,
      cumulative: cumulative ?? this.cumulative,
      barWhite: barWhite ?? this.barWhite,
      barBlack: barBlack ?? this.barBlack,
    );
  }

  /// ARGB integers under `eval`, `cum`, `white`, and `black`.
  ///
  /// Each channel is `component * 255`, rounded and clamped to 0…255, packed
  /// as `0xAARRGGBB`. Flutter's [Color] components are 0…1.
  Map<String, int> toJson() => {
        'eval': _colorToArgb(evalLine),
        'cum': _colorToArgb(cumulative),
        'white': _colorToArgb(barWhite),
        'black': _colorToArgb(barBlack),
      };

  /// Inverse of [toJson].
  ///
  /// Missing keys and non-numeric values become [Color] `0` (transparent
  /// black). Numeric values are truncated with `toInt`. Does not throw.
  factory ChartPaletteColors.fromJson(Map<String, dynamic> m) {
    int argb(String k) {
      final v = m[k];
      if (v is int) return v;
      if (v is num) return v.toInt();
      return 0;
    }

    return ChartPaletteColors(
      evalLine: Color(argb('eval')),
      cumulative: Color(argb('cum')),
      barWhite: Color(argb('white')),
      barBlack: Color(argb('black')),
    );
  }

  /// Palette for [preset].
  ///
  /// [ChartPalettePreset.theme] uses [cs] primary, secondary, and tertiary,
  /// and substitutes another scheme color when two roles are equal.
  /// [ChartPalettePreset.custom] returns [neon] because this method has no
  /// custom-color argument. Synchronous.
  static ChartPaletteColors forPreset(ChartPalettePreset preset, ColorScheme cs) {
    switch (preset) {
      case ChartPalettePreset.theme:
        final tertiary = cs.tertiary;
        final secondary = cs.secondary;
        return ChartPaletteColors(
          evalLine: cs.primary,
          cumulative: tertiary != cs.primary ? tertiary : secondary,
          barWhite: cs.primary,
          barBlack: secondary != cs.primary ? secondary : tertiary,
        );
      case ChartPalettePreset.neon:
        return neon;
      case ChartPalettePreset.sunset:
        return sunset;
      case ChartPalettePreset.ocean:
        return ocean;
      case ChartPalettePreset.custom:
        return neon;
    }
  }
}

int _colorToArgb(Color c) {
  final a = (c.a * 255.0).round().clamp(0, 255);
  final r = (c.r * 255.0).round().clamp(0, 255);
  final g = (c.g * 255.0).round().clamp(0, 255);
  final b = (c.b * 255.0).round().clamp(0, 255);
  return (a << 24) | (r << 16) | (g << 8) | b;
}
