/// Time controls the app offers, matching a subset of firmware `time_control_type_t`.
///
/// Firmware indexes run 0…14. This enum only includes the presets shown in
/// the UI; the missing indexes still exist on the board and are not selectable
/// here.
enum ChessTimeControlPreset {
  /// Clock disabled.
  noTimeLimit,

  /// Bullet, 1 minute and no increment. Firmware index 1.
  bullet1_0,

  /// Bullet, 2 minutes with a 1-second increment. Firmware index 3.
  bullet2_1,

  /// Blitz, 3 minutes and no increment. Firmware index 4.
  blitz3_0,

  /// Blitz, 3 minutes with a 2-second increment. Firmware index 5.
  blitz3_2,

  /// Blitz, 5 minutes and no increment. Firmware index 6.
  blitz5_0,

  /// Rapid, 10 minutes and no increment. Firmware index 8.
  rapid10_0,

  /// Rapid, 15 minutes with a 10-second increment. Firmware index 10.
  rapid15_10;

  /// Returns the preset whose Dart [Enum.name] equals [raw], or null.
  ///
  /// Matching is case-sensitive and does not accept the firmware integer.
  /// An unknown or empty string returns null.
  static ChessTimeControlPreset? tryParseName(String raw) {
    for (final v in ChessTimeControlPreset.values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

/// Display labels and the firmware `TIME_CONTROLS` index for a preset.
extension ChessTimeControlPresetX on ChessTimeControlPreset {
  /// Index into the firmware `TIME_CONTROLS` array.
  ///
  /// The mapping is not dense: bullet 2|1 is 3, rapid 10|0 is 8, and
  /// rapid 15|10 is 10. Indexes that this enum does not represent are never
  /// returned.
  int get firmwareType {
    switch (this) {
      case ChessTimeControlPreset.noTimeLimit:
        return 0;
      case ChessTimeControlPreset.bullet1_0:
        return 1;
      case ChessTimeControlPreset.bullet2_1:
        return 3;
      case ChessTimeControlPreset.blitz3_0:
        return 4;
      case ChessTimeControlPreset.blitz3_2:
        return 5;
      case ChessTimeControlPreset.blitz5_0:
        return 6;
      case ChessTimeControlPreset.rapid10_0:
        return 8;
      case ChessTimeControlPreset.rapid15_10:
        return 10;
    }
  }

  /// Short English label for lists (`1 min`, `3 | 2`, `No time limit`).
  ///
  /// Not localized. The pipe form means base minutes and increment seconds.
  String get title {
    switch (this) {
      case ChessTimeControlPreset.noTimeLimit:
        return 'No time limit';
      case ChessTimeControlPreset.bullet1_0:
        return '1 min';
      case ChessTimeControlPreset.bullet2_1:
        return '2 | 1';
      case ChessTimeControlPreset.blitz3_0:
        return '3 min';
      case ChessTimeControlPreset.blitz3_2:
        return '3 | 2';
      case ChessTimeControlPreset.blitz5_0:
        return '5 min';
      case ChessTimeControlPreset.rapid10_0:
        return '10 min';
      case ChessTimeControlPreset.rapid15_10:
        return '15 | 10';
    }
  }

  /// Category under [title]: `No clock`, `Bullet`, `Blitz`, or `Rapid`.
  ///
  /// Not localized.
  String get subtitle {
    switch (this) {
      case ChessTimeControlPreset.noTimeLimit:
        return 'No clock';
      case ChessTimeControlPreset.bullet1_0:
      case ChessTimeControlPreset.bullet2_1:
        return 'Bullet';
      case ChessTimeControlPreset.blitz3_0:
      case ChessTimeControlPreset.blitz3_2:
      case ChessTimeControlPreset.blitz5_0:
        return 'Blitz';
      case ChessTimeControlPreset.rapid10_0:
      case ChessTimeControlPreset.rapid15_10:
        return 'Rapid';
    }
  }
}
