/// HTTP or protocol failure while talking to the board.
class BoardApiException implements Exception {
  /// [statusCode] and [detail] are optional context for the UI and logs.
  BoardApiException(this.message, {this.statusCode, this.detail});

  /// Short English description. Compared by value in [isWebLocked].
  final String message;

  /// HTTP status when the failure came from a response. Null for local failures.
  final int? statusCode;

  /// Machine-readable reason such as `api_token_required` or `board_busy`.
  final String? detail;

  /// 403 raised when the on-board web UI has locked the HTTP API.
  ///
  /// [isWebLocked] matches this factory by the exact message `Web locked`.
  factory BoardApiException.webLocked() =>
      BoardApiException('Web locked', statusCode: 403);

  /// 403 raised when the route requires the UART `API_TOKEN`.
  factory BoardApiException.apiTokenRequired() => BoardApiException(
        'Board API token required',
        statusCode: 403,
        detail: 'api_token_required',
      );

  /// 403 raised when another client already owns the session.
  factory BoardApiException.boardBusy() => BoardApiException(
        'Board is connected to another device',
        statusCode: 403,
        detail: 'board_busy',
      );

  /// 403 raised when a pair request arrives outside pairing mode.
  factory BoardApiException.notInPairingMode() => BoardApiException(
        'Board is not in pairing mode',
        statusCode: 403,
        detail: 'not_pairing',
      );

  /// True only for HTTP 403 whose [message] is exactly `Web locked`.
  ///
  /// A 403 with a different message is not treated as the web lock, even if
  /// the board meant the same condition.
  bool get isWebLocked => statusCode == 403 && message == 'Web locked';

  /// True for HTTP 403 with [detail] `api_token_required`.
  bool get isApiTokenRequired =>
      statusCode == 403 && detail == 'api_token_required';

  /// True for HTTP 403 with [detail] `board_busy`.
  bool get isBoardBusy => statusCode == 403 && detail == 'board_busy';

  /// True for HTTP 403 with [detail] `not_pairing`.
  bool get isNotInPairingMode => statusCode == 403 && detail == 'not_pairing';

  /// `BoardApiException(<status>): <message> — <detail>` when detail is set.
  @override
  String toString() =>
      'BoardApiException($statusCode): $message${detail != null ? ' — $detail' : ''}';
}
