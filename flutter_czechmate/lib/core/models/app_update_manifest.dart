/// Parsed `app_update.json` payload from the GitHub Pages update URL.
///
/// The fetch URL lives in `kAppUpdateJsonUrl` (`app_update_defaults.dart`).
/// This type only describes the JSON body.
class AppUpdateManifest {
  /// Creates a manifest. [latestVersion] may be empty; check [isValid].
  const AppUpdateManifest({
    required this.latestVersion,
    this.minSupportedVersion,
    this.releasePageUrl,
  });

  /// Newest published app version string, compared by the update banner.
  final String latestVersion;

  /// Oldest app version still allowed to run, when the JSON provides one.
  ///
  /// Null or blank in the source JSON is stored as null.
  final String? minSupportedVersion;

  /// HTTPS link — typically the product page or GitHub Releases.
  ///
  /// Null or blank in the source JSON is stored as null.
  final String? releasePageUrl;

  /// True when [latestVersion] contains a non-whitespace character.
  bool get isValid => latestVersion.trim().isNotEmpty;

  /// Reads `latest_version`, `min_supported_version`, and `release_page_url`.
  ///
  /// Missing or non-string fields become an empty [latestVersion] or null
  /// optionals. Does not throw for a well-typed map; a missing key is
  /// treated as absent. Callers that pass a non-map should parse JSON first.
  factory AppUpdateManifest.fromJson(Map<String, dynamic> json) {
    final minRaw = (json['min_supported_version'] as String?)?.trim();
    final relRaw = (json['release_page_url'] as String?)?.trim();
    return AppUpdateManifest(
      latestVersion: (json['latest_version'] as String?)?.trim() ?? '',
      minSupportedVersion:
          minRaw == null || minRaw.isEmpty ? null : minRaw,
      releasePageUrl: relRaw == null || relRaw.isEmpty ? null : relRaw,
    );
  }
}
