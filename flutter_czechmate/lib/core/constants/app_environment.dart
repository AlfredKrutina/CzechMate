/// Compile-time flags selected with `--dart-define`.
///
/// `flutter run --dart-define=STAGING=true` turns on debug listings and
/// verbose logs that stay off in a normal release build.
class AppEnvironment {
  /// True when the binary was built with `STAGING=true`.
  ///
  /// Defaults to false, so store and release builds do not enable staging
  /// behavior unless the define is set explicitly.
  static const bool staging =
      bool.fromEnvironment('STAGING', defaultValue: false);
}
