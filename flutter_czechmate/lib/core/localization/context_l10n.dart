import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';

/// Widget-tree access to the generated CzechMate localizations.
extension AppLocalizationContext on BuildContext {
  /// Localizations inherited from the nearest [Localizations] ancestor.
  ///
  /// Throws a [StateError] when this context sits outside a
  /// `MaterialApp` / `CupertinoApp` that registered [AppLocalizations].
  /// Call it only from widgets already under the app's localization
  /// delegates. For code without a [BuildContext], use `appStringsForPrefs`.
  AppLocalizations get l10n => AppLocalizations.of(this)!;
}
