import 'package:flutter/foundation.dart';

import '../constants/app_environment.dart';

/// Detailed logs only in development / staging — in the release profile without output.
bool get appVerboseLoggingEnabled => kDebugMode || AppEnvironment.staging;

/// Prints [message] and an optional [detail] when verbose logging is on.
///
/// No-op when [appVerboseLoggingEnabled] is false, including release builds
/// that were not compiled with staging enabled. Output goes to `debugPrint`,
/// so it is throttled by the Flutter foundation logger and must not be used
/// for secrets.
void appDebugLog(String message, [Object? detail]) {
  if (!appVerboseLoggingEnabled) return;
  if (detail == null) {
    debugPrint(message);
  } else {
    debugPrint('$message | $detail');
  }
}
