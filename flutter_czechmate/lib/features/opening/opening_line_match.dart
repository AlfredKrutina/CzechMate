import '../share/share_opening.dart';
import 'opening_catalog_repository.dart';

/// Catalog line that matches a [DetectedOpening].
///
/// Name equality wins. A unique ECO hit is used when the titles differ.
OpeningLine? catalogLineMatchingOpening(
  DetectedOpening detected,
  List<OpeningLine> lines,
) {
  final eco = detected.eco.toUpperCase();
  final en = detected.en.toLowerCase();
  final cs = detected.cs.toLowerCase();
  OpeningLine? ecoOnly;
  var ecoHits = 0;
  for (final line in lines) {
    if (line.eco.toUpperCase() != eco) continue;
    ecoHits++;
    ecoOnly = line;
    final nameEn = line.nameEn.toLowerCase();
    final nameCs = line.nameCs.toLowerCase();
    if (nameEn == en || nameCs == cs) return line;
  }
  if (ecoHits == 1) return ecoOnly;
  return null;
}
