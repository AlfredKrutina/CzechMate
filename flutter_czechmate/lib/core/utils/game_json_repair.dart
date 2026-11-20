/// Parity with `GameJSONRepair.swift` — fix old JSON firmware.
class GameJsonRepair {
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
