/// Repairs one known broken status JSON shape from older firmware.
///
/// Mirrors the iOS `GameJSONRepair` helper. Only a single malformed
/// `error_state` fragment is rewritten; every other byte is left unchanged.
class GameJsonRepair {
  /// Closes a truncated `error_state` object before `restore_state`.
  ///
  /// If [s] does not contain the known broken fragment, [s] is returned
  /// unchanged. The match is a raw substring replace, so the fragment is
  /// rewritten even if it appears inside a string value.
  static String repairStatusString(String s) {
    const broken =
        '"error_state":{"active":false,"restore_state"';
    const fixed = '"error_state":{"active":false},"restore_state"';
    if (s.contains(broken)) {
      return s.replaceAll(broken, fixed);
    }
    return s;
  }
}
