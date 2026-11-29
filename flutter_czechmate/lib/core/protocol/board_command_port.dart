import '../services/ble_czechmate_client.dart';
import '../services/board_api_client.dart';
import '../services/web_socket_manager.dart';
import 'board_command_payload.dart';

/// One command set for the live board. HTTP maps onto REST paths.
/// BLE wraps the same fields in `{"cmd":...}`. OTA *start* is routed here;
/// the chunked BLE upload stays on [BleCzechmateClient].
abstract class BoardCommandPort {
  /// Plays a move from [from] to [to].
  ///
  /// [promotion] is a piece letter when the move promotes, otherwise null.
  /// [deferred] asks the physical board to count the move only after the
  /// player makes it. Completes when the transport accepts the command, not
  /// when the board has finished animating. Throws the transport's error on
  /// rejection.
  Future<void> postMove({
    required String from,
    required String to,
    String? promotion,
    bool deferred = false,
  });

  /// Starts a game. Null [fen] asks the board for the standard position.
  Future<void> postNewGame({String? fen});

  /// Resign [side] (`white` / `black`), which must be the side on move.
  Future<void> postResign({required String side});

  /// Selects a firmware time-control [type].
  ///
  /// [customMinutes] and [customIncrement] are sent only for a custom type.
  /// The indexes offered in the UI live on `ChessTimeControlPresetX.firmwareType`.
  Future<void> postTimerConfig({
    required int type,
    int? customMinutes,
    int? customIncrement,
  });

  /// Pauses the clock. No-op on the board when no clock is running.
  Future<void> postTimerPause();

  /// Resumes a paused clock.
  Future<void> postTimerResume();

  /// Lights [square] as a hint destination. Algebraic, such as `e4`.
  Future<void> postHintDestination(String square);

  /// Lights the move [from] → [to].
  Future<void> postHintMove({required String from, required String to});

  /// Turns hint LEDs off.
  Future<void> postHintClear();

  /// Clears the matrix-guard overlay.
  Future<void> postGuardClear();

  /// Setup-tutorial command. [action] is a firmware token, not localized text.
  Future<void> postSetupTutorial(String action);

  /// Starts or steps an opening. [body] is the firmware JSON object.
  Future<void> postOpening(Map<String, dynamic> body);

  /// Starts or steps a puzzle. [body] is the firmware JSON object.
  Future<void> postPuzzle(Map<String, dynamic> body);

  /// Sets matrix brightness to [percent] (firmware range, typically 0…100).
  Future<void> postBrightness(int percent);

  /// Puts the Hall sensors into their rest calibration.
  Future<void> postHallRest();

  /// Sets the lamp on or off and its RGB color.
  ///
  /// [r], [g], and [b] are firmware channel values, typically 0…255.
  /// [lampState] false turns the lamp off; the color may still be stored.
  Future<void> postLightCommand({
    required bool lampState,
    required int r,
    required int g,
    required int b,
  });

  /// Selects the lamp profile used during a game.
  Future<void> postLightGameMode();

  /// Two-color lamp pattern.
  ///
  /// [pen] is the firmware pattern id. `a*` and `b*` are the two RGB triples.
  /// [clear] drops a previous pattern before applying this one.
  Future<void> postLightPattern({
    required bool on,
    required int pen,
    required int ar,
    required int ag,
    required int ab,
    required int br,
    required int bg,
    required int bb,
    bool clear = false,
  });

  /// Turns the lamp off after [seconds] of idle. Zero disables the timer
  /// only if the firmware treats zero that way.
  Future<void> postAutoLampTimeout(int seconds);

  /// Asks the board to download [firmwareUrl].
  ///
  /// HTTP accepts the URL the board can reach. BLE requires HTTPS. This does
  /// not upload the bytes; the chunked BLE upload stays on `BleCzechmateClient`.
  Future<void> postOtaStart(String firmwareUrl);
}

/// `POST /api/...` — paths stay here, JSON bodies come from [BoardApiClient]
/// which builds them with [BoardCommandPayload].
class HttpBoardCommandPort implements BoardCommandPort {
  HttpBoardCommandPort(this._api, this.baseUrl);

  final BoardApiClient _api;
  final String baseUrl;

  @override
  Future<void> postMove({
    required String from,
    required String to,
    String? promotion,
    bool deferred = false,
  }) {
    return _api.postGameMove(
      baseUrl,
      from: from,
      to: to,
      promotion: promotion,
      deferred: deferred,
    );
  }

  @override
  Future<void> postNewGame({String? fen}) =>
      _api.postNewGame(baseUrl, fen: fen);

  @override
  Future<void> postResign({required String side}) =>
      _api.postResign(baseUrl, side: side);

  @override
  Future<void> postTimerConfig({
    required int type,
    int? customMinutes,
    int? customIncrement,
  }) {
    return _api.postTimerConfig(
      baseUrl,
      type: type,
      customMinutes: customMinutes,
      customIncrement: customIncrement,
    );
  }

  @override
  Future<void> postTimerPause() => _api.postTimerPause(baseUrl);

  @override
  Future<void> postTimerResume() => _api.postTimerResume(baseUrl);

  @override
  Future<void> postHintDestination(String square) =>
      _api.postHintHighlightDestinationOnly(baseUrl, square);

  @override
  Future<void> postHintMove({required String from, required String to}) =>
      _api.postHintHighlight(baseUrl, from: from, to: to);

  @override
  Future<void> postHintClear() => _api.postHintClear(baseUrl);

  @override
  Future<void> postGuardClear() => _api.postGuardClear(baseUrl);

  @override
  Future<void> postSetupTutorial(String action) =>
      _api.postSetupTutorial(baseUrl, action: action);

  @override
  Future<void> postOpening(Map<String, dynamic> body) =>
      _api.postOpening(baseUrl, body);

  @override
  Future<void> postPuzzle(Map<String, dynamic> body) =>
      _api.postPuzzle(baseUrl, body);

  @override
  Future<void> postBrightness(int percent) =>
      _api.postBrightness(baseUrl, percent);

  @override
  Future<void> postHallRest() => _api.postHallRest(baseUrl);

  @override
  Future<void> postLightCommand({
    required bool lampState,
    required int r,
    required int g,
    required int b,
  }) {
    return _api.postLightCommand(
      baseUrl,
      state: lampState,
      r: r,
      g: g,
      b: b,
    );
  }

  @override
  Future<void> postLightGameMode() => _api.postLightGameMode(baseUrl);

  @override
  Future<void> postLightPattern({
    required bool on,
    required int pen,
    required int ar,
    required int ag,
    required int ab,
    required int br,
    required int bg,
    required int bb,
    bool clear = false,
  }) {
    return _api.postLightPattern(
      baseUrl,
      on: on,
      pen: pen,
      ar: ar,
      ag: ag,
      ab: ab,
      br: br,
      bg: bg,
      bb: bb,
      clear: clear,
    );
  }

  @override
  Future<void> postAutoLampTimeout(int seconds) =>
      _api.postAutoLampTimeout(baseUrl, seconds);

  @override
  Future<void> postOtaStart(String firmwareUrl) =>
      _api.postBoardOtaStart(baseUrl, url: firmwareUrl);
}

/// GATT command characteristic. Does not open a second radio.
class BleBoardCommandPort implements BoardCommandPort {
  BleBoardCommandPort(this._ble);

  final BleCzechmateClient _ble;

  @override
  Future<void> postMove({
    required String from,
    required String to,
    String? promotion,
    bool deferred = false,
  }) {
    return _ble.postMove(from, to, promotion: promotion, deferred: deferred);
  }

  @override
  Future<void> postNewGame({String? fen}) => _ble.postNewGame(fen: fen);

  @override
  Future<void> postResign({required String side}) =>
      _ble.postResign(side: side);

  @override
  Future<void> postTimerConfig({
    required int type,
    int? customMinutes,
    int? customIncrement,
  }) {
    return _ble.postTimerConfig(
      type,
      customMinutes: customMinutes,
      customIncrement: customIncrement,
    );
  }

  @override
  Future<void> postTimerPause() => _ble.postTimerPause();

  @override
  Future<void> postTimerResume() => _ble.postTimerResume();

  @override
  Future<void> postHintDestination(String square) =>
      _ble.postHintHighlightDestinationOnly(square);

  @override
  Future<void> postHintMove({required String from, required String to}) =>
      _ble.postHintHighlight(from, to);

  @override
  Future<void> postHintClear() => _ble.postHintClear();

  @override
  Future<void> postGuardClear() => _ble.postGuardClear();

  @override
  Future<void> postSetupTutorial(String action) =>
      _ble.postSetupTutorial(action);

  @override
  Future<void> postOpening(Map<String, dynamic> body) =>
      _ble.postOpening(body);

  @override
  Future<void> postPuzzle(Map<String, dynamic> body) => _ble.postPuzzle(body);

  @override
  Future<void> postBrightness(int percent) => _ble.postBrightness(percent);

  @override
  Future<void> postHallRest() => _ble.postHallRest();

  @override
  Future<void> postLightCommand({
    required bool lampState,
    required int r,
    required int g,
    required int b,
  }) {
    return _ble.postLightCommand(state: lampState, r: r, g: g, b: b);
  }

  @override
  Future<void> postLightGameMode() => _ble.postLightGameMode();

  @override
  Future<void> postLightPattern({
    required bool on,
    required int pen,
    required int ar,
    required int ag,
    required int ab,
    required int br,
    required int bg,
    required int bb,
    bool clear = false,
  }) {
    return _ble.postLightPattern(
      on: on,
      pen: pen,
      ar: ar,
      ag: ag,
      ab: ab,
      br: br,
      bg: bg,
      bb: bb,
      clear: clear,
    );
  }

  @override
  Future<void> postAutoLampTimeout(int seconds) =>
      _ble.postAutoLampTimeout(seconds);

  @override
  Future<void> postOtaStart(String firmwareUrl) =>
      _ble.postOtaStart(firmwareUrl);
}

/// JSON commands on the live `/ws` session. `ok: true` means queued.
class WsBoardCommandPort implements BoardCommandPort {
  WsBoardCommandPort(this._ws);

  final SnapshotWebSocketClient _ws;

  Future<void> _send(Map<String, dynamic> body) {
    return _ws.sendCommand(body);
  }

  @override
  Future<void> postMove({
    required String from,
    required String to,
    String? promotion,
    bool deferred = false,
  }) {
    return _send(BoardCommandPayload.bleMove(
      from: from,
      to: to,
      promotion: promotion,
      deferred: deferred,
    ));
  }

  @override
  Future<void> postNewGame({String? fen}) =>
      _send(BoardCommandPayload.bleNewGame(fen: fen));

  @override
  Future<void> postResign({required String side}) =>
      _send(BoardCommandPayload.bleResign(side: side));

  @override
  Future<void> postTimerConfig({
    required int type,
    int? customMinutes,
    int? customIncrement,
  }) {
    return _send(BoardCommandPayload.bleTimerConfig(
      type: type,
      customMinutes: customMinutes,
      customIncrement: customIncrement,
    ));
  }

  @override
  Future<void> postTimerPause() =>
      _send(<String, dynamic>{'cmd': 'timer_pause'});

  @override
  Future<void> postTimerResume() =>
      _send(<String, dynamic>{'cmd': 'timer_resume'});

  @override
  Future<void> postHintDestination(String square) =>
      _send(BoardCommandPayload.bleHintDestination(square));

  @override
  Future<void> postHintMove({required String from, required String to}) =>
      _send(BoardCommandPayload.bleHintSquares(from: from, to: to));

  @override
  Future<void> postHintClear() =>
      _send(<String, dynamic>{'cmd': 'hint_clear'});

  @override
  Future<void> postGuardClear() =>
      _send(<String, dynamic>{'cmd': 'guard_clear'});

  @override
  Future<void> postSetupTutorial(String action) =>
      _send(BoardCommandPayload.bleSetupTutorial(action));

  @override
  Future<void> postOpening(Map<String, dynamic> body) =>
      _send(BoardCommandPayload.bleOpening(body));

  @override
  Future<void> postPuzzle(Map<String, dynamic> body) =>
      _send(BoardCommandPayload.blePuzzle(body));

  @override
  Future<void> postBrightness(int percent) =>
      _send(BoardCommandPayload.bleBrightness(percent));

  @override
  Future<void> postHallRest() => _send(<String, dynamic>{'cmd': 'hall_rest'});

  @override
  Future<void> postLightCommand({
    required bool lampState,
    required int r,
    required int g,
    required int b,
  }) {
    return _send(BoardCommandPayload.bleLightCommand(
      state: lampState,
      r: r,
      g: g,
      b: b,
    ));
  }

  @override
  Future<void> postLightGameMode() =>
      _send(<String, dynamic>{'cmd': 'light_game_mode'});

  @override
  Future<void> postLightPattern({
    required bool on,
    required int pen,
    required int ar,
    required int ag,
    required int ab,
    required int br,
    required int bg,
    required int bb,
    bool clear = false,
  }) {
    return _send(BoardCommandPayload.bleLightPattern(
      on: on,
      pen: pen,
      ar: ar,
      ag: ag,
      ab: ab,
      br: br,
      bg: bg,
      bb: bb,
      clear: clear,
    ));
  }

  @override
  Future<void> postAutoLampTimeout(int seconds) =>
      _send(BoardCommandPayload.bleAutoLampTimeout(seconds));

  @override
  Future<void> postOtaStart(String firmwareUrl) =>
      _send(BoardCommandPayload.bleOtaStart(firmwareUrl));
}
