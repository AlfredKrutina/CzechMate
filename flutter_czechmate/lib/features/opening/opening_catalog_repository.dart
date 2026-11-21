import 'dart:convert';

import 'package:flutter/services.dart';

import 'opening_common_mistake.dart';
import 'opening_rationale.dart';

/// Opening curriculum.
///
/// Public operations include `OpeningCurriculum`, `OpeningCurriculum.fromJson`.
class OpeningCurriculum {
  /// Creates a `OpeningCurriculum`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [id], [nameCs],
  /// [nameEn], [lineIds].
  const OpeningCurriculum({
    required this.id,
    required this.nameCs,
    required this.nameEn,
    required this.lineIds,
  });

  /// The ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String id;
  /// The name cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String nameCs;
  /// The name en.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String nameEn;
  /// The line ids.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> lineIds;

  /// Creates `OpeningCurriculum` with `OpeningCurriculum.fromJson`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes
  /// [json].
  factory OpeningCurriculum.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as Map<String, dynamic>? ?? {};
    return OpeningCurriculum(
      id: json['id'] as String,
      nameCs: name['cs'] as String? ?? json['id'] as String,
      nameEn: name['en'] as String? ?? json['id'] as String,
      lineIds: (json['line_ids'] as List<dynamic>).cast<String>(),
    );
  }
}

/// Opening line.
///
/// Public operations include `OpeningLine`, `nameForLocale`, `ideaForLocale`,
/// `commentForPlayerPly`, `commentForOpponentPly`, `subtitleForLocale`,
/// `toStartPayload`.
class OpeningLine {
  /// Creates a `OpeningLine`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [id], [eco],
  /// [nameCs], [nameEn], [side], [difficulty], and 13 more arguments.
  const OpeningLine({
    required this.id,
    required this.eco,
    required this.nameCs,
    required this.nameEn,
    required this.side,
    required this.difficulty,
    required this.startFen,
    required this.lineUci,
    required this.playerPlyIndices,
    this.checkpointPlyIndices = const [],
    this.ideaCs,
    this.ideaEn,
    this.rationale,
    this.mirrorLineId,
    this.commonMistakes = const [],
    this.stepCommentsCs = const {},
    this.stepCommentsEn = const {},
    this.opponentCommentsCs = const {},
    this.opponentCommentsEn = const {},
  });

  /// The ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String id;
  /// The ECO.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String eco;
  /// The name cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String nameCs;
  /// The name en.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String nameEn;
  /// The side.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String side;
  /// The difficulty.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int difficulty;
  /// The start FEN.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String startFen;
  /// The line UCI.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> lineUci;
  /// The player ply indices.
  ///
  /// Final field. The value is fixed after initialization. Type `List<int>`.
  final List<int> playerPlyIndices;
  /// The checkpoint ply indices.
  ///
  /// Final field. The value is fixed after initialization. Type `List<int>`.
  final List<int> checkpointPlyIndices;
  /// The idea cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? ideaCs;
  /// The idea en.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? ideaEn;
  /// The rationale.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `OpeningRationale?`.
  final OpeningRationale? rationale;
  /// The mirror line ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? mirrorLineId;
  /// The common mistakes.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<OpeningCommonMistake>`.
  final List<OpeningCommonMistake> commonMistakes;
  /// The step comments cs.
  ///
  /// Final field. The value is fixed after initialization. Type `Map<int, String>`.
  final Map<int, String> stepCommentsCs;
  /// The step comments en.
  ///
  /// Final field. The value is fixed after initialization. Type `Map<int, String>`.
  final Map<int, String> stepCommentsEn;
  /// The opponent comments cs.
  ///
  /// Final field. The value is fixed after initialization. Type `Map<int, String>`.
  final Map<int, String> opponentCommentsCs;
  /// The opponent comments en.
  ///
  /// Final field. The value is fixed after initialization. Type `Map<int, String>`.
  final Map<int, String> opponentCommentsEn;

  /// Names for locale.
  ///
  /// Takes [cs]. Returns `String`.
  String nameForLocale(String locale) =>
      locale.startsWith('cs') ? nameCs : nameEn;

  /// Ideas for locale.
  ///
  /// Takes [locale]. Returns `String?`.
  String? ideaForLocale(String locale) {
    final cs = ideaCs;
    final en = ideaEn;
    if (locale.startsWith('cs')) {
      return cs?.isNotEmpty == true ? cs : en;
    }
    return en?.isNotEmpty == true ? en : cs;
  }

  /// Comments on for player ply.
  ///
  /// Takes [playerPlyIndex], [cs]. Returns `String?`. Returns immediately when `ply
  /// == null`.
  String? commentForPlayerPly(int playerPlyIndex, [String locale = 'cs']) {
    final ply = playerPlyIndex < playerPlyIndices.length
        ? playerPlyIndices[playerPlyIndex]
        : null;
    if (ply == null) return null;
    if (locale.startsWith('cs')) {
      return stepCommentsCs[ply] ?? stepCommentsEn[ply];
    }
    return stepCommentsEn[ply] ?? stepCommentsCs[ply];
  }

  /// Comments on for opponent ply.
  ///
  /// Takes [plyIndex], [cs]. Returns `String?`. Returns immediately when `plyIndex
  /// == null`.
  String? commentForOpponentPly(int? plyIndex, [String locale = 'cs']) {
    if (plyIndex == null) return null;
    if (locale.startsWith('cs')) {
      return opponentCommentsCs[plyIndex] ?? opponentCommentsEn[plyIndex];
    }
    return opponentCommentsEn[plyIndex] ?? opponentCommentsCs[plyIndex];
  }

  /// Subtitles for locale.
  ///
  /// Takes [locale]. Returns `String?`.
  String? subtitleForLocale(String locale) {
    final fromRationale = rationale?.summaryForLocale(locale);
    if (fromRationale != null && fromRationale.isNotEmpty) {
      return fromRationale;
    }
    return locale.startsWith('cs') ? ideaCs : ideaEn;
  }

  /// Tos start payload.
  ///
  /// Takes [learn], [opponentMode]. Returns `Map<String, dynamic>`.
  Map<String, dynamic> toStartPayload({
    String mode = 'learn',
    String opponentMode = 'physical',
  }) => {
        'action': 'start',
        'line_id': id,
        'mode': mode,
        'opponent_mode': opponentMode,
        'side': side,
        'start_fen': startFen,
        'line_uci': lineUci,
        'player_ply_indices': playerPlyIndices,
        if (checkpointPlyIndices.isNotEmpty)
          'checkpoint_ply_indices': checkpointPlyIndices,
      };

  /// Creates `OpeningLine` with `OpeningLine.fromJson`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes
  /// [json].
  factory OpeningLine.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as Map<String, dynamic>? ?? {};
    final idea = json['idea'] as Map<String, dynamic>?;
    final rationaleJson = json['rationale'] as Map<String, dynamic>?;
    final steps = json['steps'] as List<dynamic>? ?? [];
    final mistakesRaw = json['common_mistakes'] as List<dynamic>? ?? [];
    final opponentRaw = json['opponent_annotations'] as List<dynamic>? ?? [];
    final mistakes = mistakesRaw
        .map((e) => OpeningCommonMistake.fromJson(e as Map<String, dynamic>))
        .toList();
    final commentsCs = <int, String>{};
    final commentsEn = <int, String>{};
    final opponentCs = <int, String>{};
    final opponentEn = <int, String>{};
    for (final raw in steps) {
      final step = raw as Map<String, dynamic>;
      final ply = (step['ply_index'] as num?)?.toInt();
      final comment = step['comment'] as Map<String, dynamic>?;
      if (ply != null && comment != null) {
        commentsCs[ply] = comment['cs'] as String? ?? '';
        commentsEn[ply] = comment['en'] as String? ?? '';
      }
    }
    for (final raw in opponentRaw) {
      final entry = raw as Map<String, dynamic>;
      final ply = (entry['ply_index'] as num?)?.toInt();
      final comment = entry['comment'] as Map<String, dynamic>?;
      if (ply != null && comment != null) {
        opponentCs[ply] = comment['cs'] as String? ?? '';
        opponentEn[ply] = comment['en'] as String? ?? '';
      }
    }
    return OpeningLine(
      id: json['id'] as String,
      eco: json['eco'] as String? ?? '',
      nameCs: name['cs'] as String? ?? json['id'] as String,
      nameEn: name['en'] as String? ?? json['id'] as String,
      side: json['side'] as String? ?? 'white',
      difficulty: (json['difficulty'] as num?)?.toInt() ?? 1,
      startFen: json['start_fen'] as String,
      lineUci: (json['line_uci'] as List<dynamic>).cast<String>(),
      playerPlyIndices:
          (json['player_ply_indices'] as List<dynamic>).cast<int>(),
      checkpointPlyIndices:
          (json['checkpoint_ply_indices'] as List<dynamic>? ?? []).cast<int>(),
      ideaCs: idea?['cs'] as String?,
      ideaEn: idea?['en'] as String?,
      rationale: rationaleJson != null
          ? OpeningRationale.fromJson(rationaleJson)
          : null,
      mirrorLineId: json['mirror_line_id'] as String?,
      commonMistakes: mistakes,
      stepCommentsCs: commentsCs,
      stepCommentsEn: commentsEn,
      opponentCommentsCs: opponentCs,
      opponentCommentsEn: opponentEn,
    );
  }
}

/// Repository that stores opening catalog data.
///
/// Public operations include `loadAll`, `loadCurricula`, `findById`.
class OpeningCatalogRepository {
  /// The asset path.
  ///
  /// Compile-time constant.
  static const assetPath = 'assets/data/openings_catalog.json';

  Future<Map<String, dynamic>> _loadRoot() async {
    final raw = await rootBundle.loadString(assetPath);
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  /// Loads all.
  ///
  /// Returns `Future<List<OpeningLine>>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller.
  Future<List<OpeningLine>> loadAll() async {
    final map = await _loadRoot();
    final list = map['openings'] as List<dynamic>;
    return list
        .map((e) => OpeningLine.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Loads curricula.
  ///
  /// Returns `Future<List<OpeningCurriculum>>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller.
  Future<List<OpeningCurriculum>> loadCurricula() async {
    final map = await _loadRoot();
    final list = map['curricula'] as List<dynamic>? ?? [];
    return list
        .map((e) => OpeningCurriculum.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Finds by ID.
  ///
  /// Takes [id]. Returns `Future<OpeningLine?>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller. Returns
  /// immediately when `line.id == id`.
  Future<OpeningLine?> findById(String id) async {
    final all = await loadAll();
    for (final line in all) {
      if (line.id == id) return line;
    }
    return null;
  }
}
