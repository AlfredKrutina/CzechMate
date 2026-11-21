import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/fen_board_parser.dart';
import '../connection/board_session_notifier.dart';
import '../game/board/chess_board_widget.dart';
import 'opening_catalog_repository.dart';

/// Miniboard in the opening lesson — sync logical positions from the snapshot (fallback start FEN).
class OpeningLessonBoardPreview extends ConsumerWidget {
  /// Creates a `OpeningLessonBoardPreview`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [line],
  /// [hintFrom], [hintTo], [checkpointSquares], [compact].
  const OpeningLessonBoardPreview({
    super.key,
    required this.line,
    this.hintFrom,
    this.hintTo,
    this.checkpointSquares = const [],
    this.compact = true,
  });

  /// The line.
  ///
  /// Final field. The value is fixed after initialization. Type `OpeningLine`.
  final OpeningLine line;
  /// The hint from.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? hintFrom;
  /// The hint to.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? hintTo;
  /// The checkpoint squares.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> checkpointSquares;
  /// The compact.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool compact;

  static bool _boardHasPieces(List<List<String>> board) {
    for (final row in board) {
      for (final cell in row) {
        final t = cell.trim();
        if (t.isNotEmpty && t != ' ') return true;
      }
    }
    return false;
  }

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context], [ref]. Returns `Widget`. Watched providers rebuild this
  /// object when they change.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(boardSessionNotifierProvider).snapshot;
    final normalized = snap?.normalizingBoardRowsFromFirmwareExportIfNeeded();
    final board = normalized?.board;
    final locale = Localizations.localeOf(context).languageCode;
    final cs = locale.startsWith('cs');
    final blackAtBottom = line.side.toLowerCase().startsWith('b');

    Widget preview;
    if (board != null && _boardHasPieces(board)) {
      final placement = placementFenFromSnapshotBoard(board);
      final fen = placement.isNotEmpty
          ? '$placement w KQkq - 0 1'
          : line.startFen;
      preview = FenBoardPreview(
        fen: fen,
        showCoordinates: !compact,
        highlightFrom: hintFrom,
        highlightTo: hintTo,
        accentSquares: checkpointSquares,
        flipped: blackAtBottom,
      );
    } else {
      preview = FenBoardPreview(
        fen: line.startFen,
        showCoordinates: !compact,
        highlightFrom: hintFrom,
        highlightTo: hintTo,
        accentSquares: checkpointSquares,
        flipped: blackAtBottom,
      );
    }

    return Semantics(
      label: cs ? 'Miniboard — logická pozice lekce' : 'Miniboard — lesson logical position',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: compact ? 280 : 360),
            child: preview,
          ),
        ),
      ),
    );
  }
}
