import 'package:flutter/material.dart';

import '../board/chess_piece_art.dart';

/// Static board raster for export (no gestures). [cells] row 0 = rank 8.
class ExportBoardPreview extends StatelessWidget {
  /// Creates a `ExportBoardPreview`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [cells],
  /// [flip], [lightSquare], [darkSquare], [padding].
  const ExportBoardPreview({
    super.key,
    required this.cells,
    this.flip = false,
    this.lightSquare = const Color(0xFFE8D4B8),
    this.darkSquare = const Color(0xFFB58863),
    this.padding = 6,
    this.showCoordinates = true,
    this.highlightFrom,
    this.highlightTo,
  });

  /// The cells.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<List<String>>`.
  final List<List<String>> cells;
  /// The flip.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool flip;
  /// The light square.
  ///
  /// Final field. The value is fixed after initialization. Type `Color`.
  final Color lightSquare;
  /// The dark square.
  ///
  /// Final field. The value is fixed after initialization. Type `Color`.
  final Color darkSquare;
  /// The padding.
  ///
  /// Final field. The value is fixed after initialization. Type `double`.
  final double padding;

  /// File and rank glyphs in the square corners.
  final bool showCoordinates;

  /// Last-move origin, such as `e2`.
  final String? highlightFrom;

  /// Last-move destination, such as `e4`.
  final String? highlightTo;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LayoutBuilder(
            builder: (context, c) {
              final side = c.maxWidth;
              return SizedBox(
                width: side,
                height: side,
                child: Stack(
                  children: [
                    Column(
                      children: List.generate(8, (displayRow) {
                        // Row 0 of [cells] is rank 8. White sits on the bottom
                        // unless [flip] is set.
                        final rankIndex = flip ? (7 - displayRow) : displayRow;
                        return Expanded(
                          child: Row(
                            children: List.generate(8, (displayCol) {
                              final fileIndex =
                                  flip ? (7 - displayCol) : displayCol;
                              final cell = _cellAt(cells, rankIndex, fileIndex);
                              final light = (fileIndex + rankIndex) % 2 == 0;
                              final fileChar =
                                  String.fromCharCode(97 + fileIndex);
                              final rankNum = 8 - rankIndex;
                              final algebraic = '$fileChar$rankNum';
                              final marked = algebraic == highlightFrom ||
                                  algebraic == highlightTo;
                              final base = light ? lightSquare : darkSquare;
                              final color = marked
                                  ? Color.alphaBlend(
                                      const Color(0x99E2B657),
                                      base,
                                    )
                                  : base;
                              final ink = color.computeLuminance() > 0.55
                                  ? const Color(0xCC2A2118)
                                  : const Color(0xE6F4EDE2);
                              final label = TextStyle(
                                fontSize: 8,
                                height: 1,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              );
                              return Expanded(
                                child: ColoredBox(
                                  color: color,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (cell.isNotEmpty)
                                        LayoutBuilder(
                                          builder: (_, cellConstraints) {
                                            final psz = cellConstraints
                                                    .biggest.shortestSide *
                                                0.86;
                                            return Center(
                                              child: ChessPieceArt(
                                                fenGlyph: cell,
                                                squareSide: psz,
                                                algebraic: algebraic,
                                              ),
                                            );
                                          },
                                        ),
                                      if (showCoordinates && displayCol == 0)
                                        Positioned(
                                          left: 2,
                                          top: 1,
                                          child: Text('$rankNum', style: label),
                                        ),
                                      if (showCoordinates && displayRow == 7)
                                        Positioned(
                                          right: 2,
                                          bottom: 1,
                                          child: Text(fileChar, style: label),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

String _cellAt(List<List<String>> cells, int rank, int file) {
  if (rank < 0 || file < 0 || rank >= cells.length) return '';
  final row = cells[rank];
  if (file >= row.length) return '';
  return row[file].trim();
}
